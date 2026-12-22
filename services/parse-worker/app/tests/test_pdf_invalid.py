"""坏 PDF 输入契约守卫（B10 / S4-9，U9）。

改动前：`POST /parse` 对 `%PDF-1.4 fake` 这类损坏字节调用 fitz.open 抛 FileDataError，未捕获 → 500；
BullMQ 消费函数只捕获 PdfEngineUnavailable，坏 PDF 会以未处理异常结束任务。
本测试锁定：
1. 损坏 / 截断 / 乱码 / 空页 / 加密 PDF 统一抛 PdfParseError（稳定错误码 pdf_invalid）；
2. 合法 PDF 抽取行为不回归；
3. `POST /parse` 对坏 PDF 返回 422 + detail.code=pdf_invalid，而不是 500；
4. `process_bullmq_job` 对坏 PDF 返回 engine=error 的载荷且不抛异常，后续任务仍能正常处理。

运行（services/parse-worker 下）：.venv\\Scripts\\python.exe -m app.tests.test_pdf_invalid
"""
from __future__ import annotations

import asyncio
import io
import os
from types import SimpleNamespace
from unittest.mock import patch

from fastapi import HTTPException, UploadFile

from app.main import parse_pdf, process_bullmq_job
from app.pdf import PdfParseError, extract_text_or_images

TOKEN = "b10-parse-worker-token-7d3f9a2c"
EMPTY_PDF = b"%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF"


def test_error_code_is_stable() -> None:
    assert issubclass(PdfParseError, ValueError)
    assert PdfParseError.code == "pdf_invalid", PdfParseError.code
    exc = PdfParseError("cannot open PDF: boom")
    assert exc.code == "pdf_invalid"
    print("test_error_code_is_stable OK", PdfParseError.code)


def test_invalid_pdfs_raise_parse_error() -> None:
    samples = [
        ("fake-header", b"%PDF-1.4 fake", "cannot open pdf"),
        ("truncated-header", b"%PDF-", "cannot open pdf"),
        ("binary-garbage", b"%PDF-1.7\n" + bytes(range(256)) * 4, "cannot open pdf"),
        ("zero-pages", EMPTY_PDF, "no pages"),
    ]
    for name, raw, expected_fragment in samples:
        try:
            extract_text_or_images(raw)
        except PdfParseError as exc:
            assert exc.code == "pdf_invalid", exc.code
            message = str(exc)
            assert message, name
            assert expected_fragment in message.lower(), (name, message)
            print(f"test_invalid_pdfs_raise_parse_error OK {name}: {message[:80]}")
        else:
            raise AssertionError(f"{name}: expected PdfParseError, got success")


def test_encrypted_pdf_raises_parse_error() -> None:
    import fitz

    doc = fitz.open()
    page = doc.new_page()
    page.insert_text((72, 72), "Blood test report: WBC 6.2 RBC 4.5 HGB 132 g/L")
    encrypted = doc.tobytes(
        encryption=fitz.PDF_ENCRYPT_AES_256,
        owner_pw="owner-secret",
        user_pw="user-secret",
    )
    doc.close()
    try:
        extract_text_or_images(encrypted)
    except PdfParseError as exc:
        assert exc.code == "pdf_invalid"
        assert "encrypted" in str(exc).lower(), str(exc)
        print("test_encrypted_pdf_raises_parse_error OK", str(exc))
    else:
        raise AssertionError("encrypted PDF must be rejected as unreadable input")


def test_valid_pdf_still_extracts() -> None:
    import fitz

    doc = fitz.open()
    page = doc.new_page()
    page.insert_text((72, 72), "Blood test report: WBC 6.2 RBC 4.5 HGB 132 g/L")
    raw = doc.tobytes()
    doc.close()
    text, images = extract_text_or_images(raw)
    assert "WBC 6.2" in text, repr(text)
    assert "HGB 132" in text, repr(text)
    assert images == [], len(images)
    print("test_valid_pdf_still_extracts OK", text)


def test_parse_endpoint_bad_pdf_returns_422_with_code() -> None:
    async def call() -> None:
        await parse_pdf(
            file=UploadFile(file=io.BytesIO(b"%PDF-1.4 fake"), filename="bad.pdf"),
            hospital="",
            report_type="",
            x_parse_worker_token=TOKEN,
        )

    with patch.dict(os.environ, {"PARSE_WORKER_TOKEN": TOKEN}):
        try:
            asyncio.run(call())
        except HTTPException as exc:
            assert exc.status_code == 422, exc.status_code
            assert isinstance(exc.detail, dict), exc.detail
            assert exc.detail.get("code") == "pdf_invalid", exc.detail
            assert exc.detail.get("message"), exc.detail
            assert "Failed to open stream" in str(exc.detail["message"]), exc.detail
            print("test_parse_endpoint_bad_pdf_returns_422_with_code OK", exc.status_code, exc.detail)
        else:
            raise AssertionError("expected HTTPException(422) for bad PDF")


def test_bullmq_job_bad_pdf_returns_error_payload_and_worker_continues() -> None:
    async def run() -> tuple[dict, dict]:
        bad_job = SimpleNamespace(
            id="job-bad",
            data={
                "jobId": "job-bad",
                "patientId": "smoke",
                "objectKey": "uploads/smoke/bad.pdf",
                "hospitalHint": "",
                "reportType": "",
                "text": None,
            },
        )
        with patch("app.main.fetch_object_bytes", return_value=b"%PDF-1.4 fake"):
            bad_payload = await process_bullmq_job(bad_job)
        good_job = SimpleNamespace(
            id="job-good",
            data={
                "jobId": "job-good",
                "hospitalHint": "",
                "reportType": "",
                "text": "血常规报告 白细胞 6.2",
            },
        )
        stub = SimpleNamespace(items=[], date=None, engine_detail="stub-ai")
        with patch("app.main.ai_parse", return_value=stub) as ai:
            good_payload = await process_bullmq_job(good_job)
            ai.assert_called_once()
        return bad_payload, good_payload

    bad_payload, good_payload = asyncio.run(run())
    assert bad_payload["engine"] == "error", bad_payload
    assert bad_payload["error"].startswith("pdf_invalid: "), bad_payload["error"]
    assert "Failed to open stream" in bad_payload["error"], bad_payload["error"]
    assert bad_payload["items"] == [], bad_payload["items"]
    # 同一消费函数随后继续处理正常任务，证明坏任务不会让 worker 崩掉。
    assert good_payload["engine"] == "ai-empty", good_payload
    assert good_payload["items"] == [], good_payload["items"]
    print("test_bullmq_job_bad_pdf_returns_error_payload_and_worker_continues OK")
    print("  bad_payload =", bad_payload)
    print("  next_payload =", good_payload)


if __name__ == "__main__":
    test_error_code_is_stable()
    test_invalid_pdfs_raise_parse_error()
    test_encrypted_pdf_raises_parse_error()
    test_valid_pdf_still_extracts()
    test_parse_endpoint_bad_pdf_returns_422_with_code()
    test_bullmq_job_bad_pdf_returns_error_payload_and_worker_continues()
    print("ALL_PASS")

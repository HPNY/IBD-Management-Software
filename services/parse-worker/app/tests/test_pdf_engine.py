"""PDF 引擎缺失可见性守卫（P2-8）。

改动前：`import fitz` 的 ImportError 被吞掉并返回 ("", [])，job 以 engine="ai-empty" 成功完成。
本测试锁定「缺失必须抛 PdfEngineUnavailable」与「/health 必须暴露引擎状态」。

运行：python -m app.tests.test_pdf_engine
"""
from __future__ import annotations

import sys
from unittest.mock import patch

from app.pdf import PdfEngineUnavailable, extract_text_or_images


def test_error_code_is_stable() -> None:
    """错误码是给上层（API 落库、用户可见文案）用的契约，不得随文案漂移。"""
    assert PdfEngineUnavailable.code == "pdf_engine_unavailable", PdfEngineUnavailable.code
    print("test_error_code_is_stable OK", PdfEngineUnavailable.code)


def test_missing_engine_raises() -> None:
    """P2-8 核心：pymupdf 缺失必须抛错，不能静默返回空文本。"""
    with patch.dict(sys.modules, {"fitz": None}):
        try:
            extract_text_or_images(b"%PDF-1.4 fake")
        except PdfEngineUnavailable as exc:
            assert exc.code == "pdf_engine_unavailable"
            assert "pymupdf" in str(exc), str(exc)
            print("test_missing_engine_raises OK", str(exc)[:60])
            return
    raise AssertionError("expected PdfEngineUnavailable, got silent empty result")


def test_health_reports_pymupdf() -> None:
    """运维要能从 /health 一眼看出引擎是否就绪。"""
    from app.main import health

    payload = health()
    assert "pymupdf" in payload, payload
    assert isinstance(payload["pymupdf"], bool), payload["pymupdf"]
    print("test_health_reports_pymupdf OK", payload["pymupdf"])


if __name__ == "__main__":
    test_error_code_is_stable()
    test_missing_engine_raises()
    test_health_reports_pymupdf()
    print("ALL_PASS")

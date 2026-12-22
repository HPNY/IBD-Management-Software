"""PDF text/image extraction via PyMuPDF."""

from __future__ import annotations


class PdfEngineUnavailable(RuntimeError):
    """PyMuPDF 不可用；错误码稳定，供上层映射为明确的失败原因。"""

    code = "pdf_engine_unavailable"


class PdfParseError(ValueError):
    """输入不是可正常解析的 PDF（损坏、加密、空页）；错误码稳定，供 HTTP 4xx 与队列错误载荷使用。"""

    code = "pdf_invalid"


def extract_text_or_images(raw: bytes) -> tuple[str, list[bytes]]:
    """Return (text, page_images).

    Raises PdfEngineUnavailable without PyMuPDF, or PdfParseError when the bytes
    are not a readable, unencrypted, non-empty PDF (B10 / S4-9, U9).
    """
    try:
        import fitz  # pymupdf
    except ImportError as exc:
        raise PdfEngineUnavailable(
            "pymupdf is not installed; install requirements.lock (pymupdf==1.28.2)"
        ) from exc

    try:
        doc = fitz.open(stream=raw, filetype="pdf")
    except Exception as exc:
        # PyMuPDF 对损坏/截断的输入抛 FileDataError / EmptyFileError 等（均非 PdfEngineUnavailable），
        # 这里统一转成稳定错误码，避免穿透到 HTTP 层变成未捕获 500 或让队列任务崩掉。
        raise PdfParseError(f"cannot open PDF: {exc}") from exc

    try:
        if getattr(doc, "needs_pass", False):
            raise PdfParseError("encrypted PDF requires a password")
        if doc.page_count <= 0:
            raise PdfParseError("PDF has no pages")

        texts: list[str] = []
        images: list[bytes] = []
        for page in doc:
            page_text = page.get_text("text") or ""
            texts.append(page_text)
            # 低文本页视为扫描件，3x 栅格化
            if len(page_text.strip()) < 40:
                pix = page.get_pixmap(matrix=fitz.Matrix(3, 3))
                images.append(pix.tobytes("png"))
        return "\n".join(texts).strip(), images
    except PdfParseError:
        raise
    except Exception as exc:
        # 页级损坏/解码失败同样按坏 PDF 返回 4xx，而不是 500。
        raise PdfParseError(f"failed to read PDF: {exc}") from exc
    finally:
        try:
            doc.close()
        except Exception:
            # 关闭失败不应覆盖已经得到的解析结果/坏输入错误。
            pass

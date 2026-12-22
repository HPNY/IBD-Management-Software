"""PDF text/image extraction via PyMuPDF."""

from __future__ import annotations


class PdfEngineUnavailable(RuntimeError):
    """PyMuPDF 不可用；错误码稳定，供上层映射为明确的失败原因。"""

    code = "pdf_engine_unavailable"


def extract_text_or_images(raw: bytes) -> tuple[str, list[bytes]]:
    """Return (text, page_images). Raises PdfEngineUnavailable without PyMuPDF."""
    try:
        import fitz  # pymupdf
    except ImportError as exc:
        raise PdfEngineUnavailable(
            "pymupdf is not installed; install requirements.lock (pymupdf==1.28.2)"
        ) from exc

    doc = fitz.open(stream=raw, filetype="pdf")
    texts: list[str] = []
    images: list[bytes] = []

    for page in doc:
        page_text = page.get_text("text") or ""
        texts.append(page_text)
        # 低文本页视为扫描件，3x 栅格化
        if len(page_text.strip()) < 40:
            pix = page.get_pixmap(matrix=fitz.Matrix(3, 3))
            images.append(pix.tobytes("png"))

    doc.close()
    return "\n".join(texts).strip(), images

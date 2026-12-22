"""Parse worker entry: health API + BullMQ consumer."""

from __future__ import annotations

import asyncio
import hmac
import importlib.util
import logging
import os
from contextlib import asynccontextmanager
from typing import Any
from urllib.parse import urlparse

from fastapi import FastAPI, File, Header, HTTPException, UploadFile
from pydantic import BaseModel

from .ai_engine import ai_parse
from .pdf import PdfEngineUnavailable, PdfParseError, extract_text_or_images
from .skill_engine import load_skill, skill_parse

logger = logging.getLogger("parse-worker")
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
)

QUEUE_NAME = os.getenv("PARSE_QUEUE", "parse")
WORKER_TOKEN_HEADER = "X-Parse-Worker-Token"
_PLACEHOLDER_TOKENS = {"dev-parse-worker", "change-me", "changeme", "test-token"}


def _load_worker_token() -> str:
    """读取并校验 PARSE_WORKER_TOKEN（B5 / P2-9，决策 U9）。

    缺失或仍是占位值时直接拒绝启动，不做「静默放行」——
    否则任何能访问 8081 的人都能触发解析任务，消耗队列与 LLM 额度。
    """
    token = (os.getenv("PARSE_WORKER_TOKEN") or "").strip()
    if not token:
        raise RuntimeError(
            "PARSE_WORKER_TOKEN is required. Set a strong random value "
            "(e.g. `openssl rand -hex 32`) and send it as the "
            f"{WORKER_TOKEN_HEADER} header when calling /parse."
        )
    if token.lower() in _PLACEHOLDER_TOKENS or "change-me" in token.lower():
        raise RuntimeError("PARSE_WORKER_TOKEN must not be a placeholder value")
    return token


def _assert_worker_token(provided: str) -> None:
    """定长比较（hmac.compare_digest），避免时序侧信道。"""
    expected = _load_worker_token()
    if not hmac.compare_digest((provided or "").encode(), expected.encode()):
        raise HTTPException(status_code=401, detail="invalid worker token")


class ParseResult(BaseModel):
    engine: str
    date: str | None = None
    items: list[dict[str, Any]] = []
    skill_version: str | None = None
    engine_detail: str | None = None
    error: str | None = None


def redis_connection_options() -> dict[str, Any]:
    """REDIS_URL -> redis 客户端连接参数（B5 / P2-9，决策 U10）。

    此前只取 host/port/password，丢弃了 scheme 与路径：
    - `rediss://` 被当成明文连（TLS 静默失效）；
    - `/3` 这类 db 编号被忽略（worker 与 api 可能落在不同 db）。
    现在补上 ssl / db / username 透传。
    """
    redis_url = os.getenv("REDIS_URL", "redis://127.0.0.1:6379")
    parsed = urlparse(redis_url)
    opts: dict[str, Any] = {
        "host": parsed.hostname or "127.0.0.1",
        "port": parsed.port or 6379,
    }
    if parsed.password:
        opts["password"] = parsed.password
    # Redis 6+ ACL：用户名非 default 时需一并透传
    if parsed.username and parsed.username not in ("", "default"):
        opts["username"] = parsed.username
    db_segment = (parsed.path or "").lstrip("/")
    if db_segment:
        try:
            opts["db"] = int(db_segment)
        except ValueError:
            logger.warning("REDIS_URL db segment is not a number: %r", parsed.path)
    if parsed.scheme == "rediss":
        opts["ssl"] = True
    return opts


def run_pipeline(
    *,
    raw_pdf: bytes | None,
    text: str | None,
    hospital: str,
    report_type: str,
    skill: dict[str, Any] | None = None,
) -> ParseResult:
    images: list[bytes] = []
    if text is None and raw_pdf is not None:
        text, images = extract_text_or_images(raw_pdf)

    # 1) 任务下发的库内 Skill 优先  2) 本地样例 Skill  3) AI
    effective_skill = skill
    if effective_skill is None and hospital and report_type:
        effective_skill = load_skill(hospital, report_type)

    if effective_skill is not None:
        parsed = skill_parse(effective_skill, text or "")
        if parsed.items:
            return ParseResult(
                engine="skill",
                date=parsed.date,
                items=[i.model_dump() for i in parsed.items],
                skill_version=effective_skill.get("version"),
            )

    parsed = ai_parse(text=text or "", images=images)
    return ParseResult(
        engine="ai" if parsed.items else "ai-empty",
        date=parsed.date,
        items=[i.model_dump() for i in parsed.items],
        engine_detail=parsed.engine_detail,
    )


# M4：单次取件大小上限（与 /parse 的 20MB 一致），防超大对象耗尽内存。
MAX_FETCH_BYTES = 20 * 1024 * 1024


def _read_limited(stream) -> bytes:
    """M4：受限读取，超过 MAX_FETCH_BYTES 即截断抛错，防内存耗尽。"""
    chunks: list[bytes] = []
    total = 0
    while True:
        chunk = stream.read(1024 * 1024)
        if not chunk:
            break
        total += len(chunk)
        if total > MAX_FETCH_BYTES:
            raise ValueError(f"object too large (> {MAX_FETCH_BYTES} bytes)")
        chunks.append(chunk)
    return b"".join(chunks)


def fetch_object_bytes(data: dict[str, Any]) -> bytes | None:
    """按 storage.driver 取直传对象。"""
    object_key = data.get("objectKey") or ""
    # H8 加固：拒绝 URL（SSRF）、绝对路径与穿越段；仅允许相对 uploads/ 形状的对象键。
    if object_key.startswith(("http://", "https://")) or os.path.isabs(object_key) or "\\" in object_key or ".." in object_key.split("/"):
        raise ValueError(f"unsafe objectKey rejected: {object_key[:64]}")
    if not object_key:
        return None

    storage = data.get("storage") or {}
    driver = storage.get("driver") or os.getenv("STORAGE_DRIVER", "local")

    if object_key.startswith("http://") or object_key.startswith("https://"):
        import urllib.request

        with urllib.request.urlopen(object_key, timeout=60) as resp:  # noqa: S310
            return _read_limited(resp)

    if driver == "s3":
        try:
            import boto3  # noqa: PLC0415
        except ImportError as exc:
            raise RuntimeError("boto3 required for S3 storage") from exc
        bucket = storage.get("bucket") or os.getenv("S3_BUCKET")
        endpoint = storage.get("endpoint") or os.getenv("S3_ENDPOINT")
        client = boto3.client(
            "s3",
            endpoint_url=endpoint,
            aws_access_key_id=os.getenv("S3_ACCESS_KEY_ID"),
            aws_secret_access_key=os.getenv("S3_SECRET_ACCESS_KEY"),
            region_name=os.getenv("S3_REGION", "us-east-1"),
        )
        obj = client.get_object(Bucket=bucket, Key=object_key)
        return _read_limited(obj["Body"])

    # local：objectKey 相对 STORAGE_LOCAL_DIR，也允许绝对路径
    local_dir = storage.get("localDir") or os.getenv("STORAGE_LOCAL_DIR", "var/uploads")
    candidates = []
    if os.path.isabs(object_key):
        candidates.append(object_key)
    candidates.append(os.path.join(local_dir, object_key))
    candidates.append(object_key)  # 兼容 worker 与 API 同机绝对相对路径
    for path in candidates:
        if os.path.isfile(path):
            with open(path, "rb") as f:
                return _read_limited(f)
    raise FileNotFoundError(f"object not found: {object_key}")


async def process_bullmq_job(job, *args: Any) -> dict[str, Any]:
    # bullmq-py 会传入 (job, token) 等额外位置参数
    data = job.data or {}
    text = data.get("text")
    raw: bytes | None = None

    if not text:
        raw = fetch_object_bytes(data)
        if raw is not None and not raw.lstrip()[:5].startswith(b"%PDF"):
            # 非 PDF（如 txt/ocr 文本）按文本处理
            try:
                text = raw.decode("utf-8")
                raw = None
            except UnicodeDecodeError:
                pass

    try:
        payload = run_pipeline(
            raw_pdf=raw,
            text=text,
            hospital=data.get("hospitalHint") or "",
            report_type=data.get("reportType") or "",
            skill=data.get("skill"),
        ).model_dump()
    except PdfEngineUnavailable as exc:
        # P2-8：引擎缺失是明确失败，不能静默降级成「解析出空文本」。
        payload = ParseResult(
            engine="error",
            error=f"{exc.code}: {exc}",
        ).model_dump()
    except PdfParseError as exc:
        # B10 / S4-9（U9）：坏/加密/空页 PDF 是可预期的坏输入，返回稳定错误载荷；
        # 消费函数正常返回，worker 不因单个坏任务崩掉，后续任务继续处理。
        payload = ParseResult(
            engine="error",
            error=f"{exc.code}: {exc}",
        ).model_dump()
    logger.info(
        "job %s engine=%s items=%d",
        data.get("jobId") or job.id,
        payload["engine"],
        len(payload.get("items") or []),
    )
    return payload


async def run_bullmq_worker() -> None:
    from bullmq import Worker

    connection = redis_connection_options()
    worker = Worker(
        QUEUE_NAME,
        process_bullmq_job,
        {
            "connection": connection,
            "concurrency": int(os.getenv("PARSE_CONCURRENCY", "2")),
        },
    )
    logger.info(
        "BullMQ worker listening queue=%s redis=%s:%s",
        QUEUE_NAME,
        connection["host"],
        connection["port"],
    )
    stop = asyncio.Event()
    try:
        await stop.wait()
    finally:
        await worker.close()


@asynccontextmanager
async def lifespan(app: FastAPI):
    # U9：token 缺失即拒绝启动（在开始接收请求前失败，不进入服务态）。
    _load_worker_token()
    task: asyncio.Task | None = None
    if os.getenv("REDIS_URL"):
        task = asyncio.create_task(run_bullmq_worker())
        logger.info("BullMQ background task started")
    else:
        logger.warning("REDIS_URL not set; queue consumer disabled")
    yield
    if task:
        task.cancel()
        try:
            await task
        except asyncio.CancelledError:
            pass


app = FastAPI(title="ibd-parse-worker", version="0.1.0", lifespan=lifespan)


@app.get("/health")
def health() -> dict[str, Any]:
    from .ai_engine import llm_port_config

    llm = llm_port_config()
    return {
        "status": "ok",
        "service": "ibd-parse-worker",
        "queue": QUEUE_NAME,
        "redis_configured": str(bool(os.getenv("REDIS_URL"))).lower(),
        "llm_configured": str(bool(llm["base"] and llm["key_set"])).lower(),
        "llm_model": llm["model"],
        "pymupdf": importlib.util.find_spec("fitz") is not None,
    }


@app.post("/parse", response_model=ParseResult)
async def parse_pdf(
    file: UploadFile = File(...),
    hospital: str = "",
    report_type: str = "",
    x_parse_worker_token: str = Header(default="", alias=WORKER_TOKEN_HEADER),
) -> ParseResult:
    # B5 / P2-9：该端点此前完全无鉴权，任何来源都能提交 20MB 文件并触发 LLM 调用。
    _assert_worker_token(x_parse_worker_token)
    # H7 加固：限制上传大小 + 校验 PDF 魔数，拒绝非 PDF 与超大文件。
    raw = await file.read(20 * 1024 * 1024 + 1)
    if len(raw) > 20 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="file too large (>20MB)")
    if not raw.startswith(b"%PDF"):
        raise HTTPException(status_code=415, detail="not a PDF")
    try:
        return run_pipeline(
            raw_pdf=raw,
            text=None,
            hospital=hospital,
            report_type=report_type,
        )
    except PdfEngineUnavailable as exc:
        # 引擎未就绪 → 503（依赖不可用），与请求本身的 4xx 区分。
        raise HTTPException(
            status_code=503,
            detail={"code": exc.code, "message": str(exc)},
        ) from exc
    except PdfParseError as exc:
        # B10 / S4-9（U9）：坏 PDF 是请求内容问题 → 422 并带稳定错误码，不再 500。
        logger.warning("reject invalid PDF upload: %s", exc)
        raise HTTPException(
            status_code=422,
            detail={"code": exc.code, "message": str(exc)},
        ) from exc


def main() -> None:
    import uvicorn

    port = int(os.getenv("PORT", "8081"))
    uvicorn.run(app, host="0.0.0.0", port=port)


if __name__ == "__main__":
    main()

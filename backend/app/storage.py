"""Saving uploaded photos and videos.

Now: files go to the `media/` folder on this computer.
Step 4: the same function writes to AWS S3 instead.
Step 9: thumbnails move to an AWS Lambda that runs whenever a photo lands in S3.
"""
import uuid
from pathlib import Path

from fastapi import HTTPException, UploadFile
from PIL import Image, ImageOps

from . import video
from .config import MAX_IMAGE_MB, MAX_VIDEO_MB, MEDIA_DIR

IMAGE_TYPES = {"image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp", "image/gif": ".gif"}
VIDEO_TYPES = {"video/mp4": ".mp4", "video/quicktime": ".mov", "video/webm": ".webm"}
EXT_TYPES = {".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png", ".webp": "image/webp",
             ".gif": "image/gif", ".mp4": "video/mp4", ".mov": "video/quicktime", ".webm": "video/webm"}
THUMB_SIZE = 960  # sharp on today's phones; the app shrinks it for small tiles
Image.MAX_IMAGE_PIXELS = 60_000_000  # over twice this is refused ("decompression bomb": tiny file, huge picture)


def _read_limited(upload: UploadFile, limit_mb: int) -> bytes:
    data = upload.file.read(limit_mb * 1024 * 1024 + 1)
    if len(data) > limit_mb * 1024 * 1024:
        raise HTTPException(413, f"File too big (max {limit_mb} MB)")
    if not data:
        raise HTTPException(400, "Empty file")
    return data


def looks_like_video(data: bytes) -> bool:
    """Check the file's own first bytes. The name and type the sender claims can't be trusted."""
    return data[4:8] in (b"ftyp", b"moov", b"mdat", b"wide", b"free", b"skip") or data[:4] == b"\x1aE\xdf\xa3"


def save_upload(upload: UploadFile, folder: str, images_only: bool = False) -> dict:
    """Save one file. Returns {"path", "thumb", "kind", "width", "height"} with paths
    relative to MEDIA_DIR, served by the API at /media/<path>."""
    ctype = (upload.content_type or "").lower()
    if ctype not in IMAGE_TYPES and ctype not in VIDEO_TYPES:
        # Some phones send "application/octet-stream" — fall back to the file extension.
        ctype = EXT_TYPES.get(Path(upload.filename or "").suffix.lower(), ctype)
    is_image = ctype in IMAGE_TYPES
    if not is_image and (images_only or ctype not in VIDEO_TYPES):
        raise HTTPException(415, "Only photos (jpg, png, webp, gif)" + ("" if images_only else " or videos (mp4, mov, webm)"))

    data = _read_limited(upload, MAX_IMAGE_MB if is_image else MAX_VIDEO_MB)
    name = uuid.uuid4().hex  # random name: nobody can guess another file's URL
    out_dir = MEDIA_DIR / folder
    out_dir.mkdir(parents=True, exist_ok=True)

    if not is_image and not looks_like_video(data):
        raise HTTPException(415, "That file isn't a valid video")
    if not is_image:
        path = out_dir / (name + VIDEO_TYPES[ctype])
        with path.open("wb") as f:
            for piece in ([data] if ctype == "video/webm" else video.prepare(data)):
                f.write(piece)
        rel = f"{folder}/{path.name}"
        return {"path": rel, "thumb": rel, "kind": "video", "width": 0, "height": 0}

    from io import BytesIO
    try:
        img = Image.open(BytesIO(data), formats=("JPEG", "PNG", "WEBP", "GIF"))
        img = ImageOps.exif_transpose(img)  # respect phone rotation
    except Exception:
        raise HTTPException(415, "That file isn't a valid image")
    width, height = img.size
    # Re-encode instead of saving the raw bytes: strips GPS location and other hidden metadata.
    img = img.convert("RGB")
    full = out_dir / f"{name}.jpg"
    img.thumbnail((2048, 2048))
    img.save(full, "JPEG", quality=88)
    thumb = out_dir / f"{name}_t.jpg"
    img.thumbnail((THUMB_SIZE, THUMB_SIZE))
    img.save(thumb, "JPEG", quality=80)
    return {"path": f"{folder}/{full.name}", "thumb": f"{folder}/{thumb.name}", "kind": "photo",
            "width": width, "height": height}


def delete_files(*rel_paths: str | None) -> None:
    for rel in set(p for p in rel_paths if p):
        try:
            (MEDIA_DIR / rel).unlink(missing_ok=True)
        except OSError:
            pass


def url(rel: str | None) -> str | None:
    return f"/media/{rel}" if rel else None

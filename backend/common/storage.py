"""Django Storage backend backed by Cloudinary (reads ``CLOUDINARY_URL``)."""

from __future__ import annotations

import os

import cloudinary
import cloudinary.api
import cloudinary.exceptions
import cloudinary.uploader
import cloudinary.utils
import requests
from django.core.files.base import ContentFile
from django.core.files.storage import Storage
from django.utils.deconstruct import deconstructible


@deconstructible
class CloudinaryMediaStorage(Storage):
    """Store uploaded media files in Cloudinary using ``CLOUDINARY_URL``."""

    def __init__(self) -> None:
        cloudinary.config(secure=True)

    @staticmethod
    def _public_id(name: str) -> str:
        # Normalize Windows-style separators and strip extension so Cloudinary
        # stores the format separately rather than duplicating ".jpg.jpg".
        normalized = name.replace("\\", "/").lstrip("/")
        stem, _ = os.path.splitext(normalized)
        return stem or normalized

    def _open(self, name: str, mode: str = "rb") -> ContentFile:
        resp = requests.get(self.url(name), timeout=30)
        resp.raise_for_status()
        return ContentFile(resp.content, name=name)

    def _save(self, name: str, content) -> str:
        if hasattr(content, "seek"):
            content.seek(0)
        public_id = self._public_id(name)
        result = cloudinary.uploader.upload(
            content,
            public_id=public_id,
            resource_type="auto",
            overwrite=False,
            unique_filename=False,
        )
        fmt = result.get("format")
        saved_id = result["public_id"]
        return f"{saved_id}.{fmt}" if fmt else saved_id

    def exists(self, name: str) -> bool:
        try:
            cloudinary.api.resource(self._public_id(name))
            return True
        except cloudinary.exceptions.NotFound:
            return False
        except Exception:
            return False

    def delete(self, name: str) -> None:
        if not name:
            return
        cloudinary.uploader.destroy(self._public_id(name), invalidate=True)

    def size(self, name: str) -> int:
        info = cloudinary.api.resource(self._public_id(name))
        return int(info.get("bytes", 0))

    def url(self, name: str | None) -> str:
        if not name:
            return ""
        normalized = name.replace("\\", "/").lstrip("/")
        url, _ = cloudinary.utils.cloudinary_url(normalized, secure=True)
        return url

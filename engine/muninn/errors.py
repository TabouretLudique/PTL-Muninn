"""Errors the engine can raise. Each carries a short machine code for the protocol."""

from __future__ import annotations


class MuninnError(Exception):
    code = "error"

    def __init__(self, message: str = "", **details):
        super().__init__(message)
        self.details = details


class ConfigError(MuninnError):
    code = "config"


class VolumeNotFound(MuninnError):
    code = "volume_not_found"


class VolumeMismatch(MuninnError):
    """A drive with the right name but the wrong disk ID is connected."""

    code = "volume_mismatch"


class SourceGone(MuninnError):
    """The card (or source folder) disappeared, for example it was unplugged."""

    code = "source_gone"


class DestinationGone(MuninnError):
    """The destination drive disappeared or stopped accepting writes."""

    code = "destination_gone"


class DestinationFull(MuninnError):
    code = "destination_full"


class DestinationExists(MuninnError):
    """A file already sits under the final name. Nothing is ever overwritten."""

    code = "destination_exists"


class SourceChanged(MuninnError):
    """The source file changed while it was being copied."""

    code = "source_changed"


class VerifyError(MuninnError):
    """The copy read back from the destination does not match the source."""

    code = "verify_failed"


class Cancelled(MuninnError):
    code = "cancelled"


class Busy(MuninnError):
    """Another import is running on this data folder."""

    code = "busy"


class NeedsAnswer(MuninnError):
    """The plan cannot run until a question is answered (place name, culled or not)."""

    code = "needs_answer"

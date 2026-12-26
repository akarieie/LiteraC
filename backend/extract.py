"""Parse an untrusted document in a short-lived worker."""
import io
import sys

if sys.platform.startswith("linux"):
    import resource
    resource.setrlimit(resource.RLIMIT_AS, (512 * 1024**2, 512 * 1024**2))

from pypdf import PdfReader

reader = PdfReader(io.BytesIO(sys.stdin.buffer.read()))
if reader.is_encrypted or not 1 <= len(reader.pages) <= 30:
    sys.exit(1)
pages = []
for page in reader.pages:
    text = (page.extract_text() or "").strip()
    if text:
        pages.append(text)
    elif page.images:
        sys.exit(1)
passage = "\n\n".join(pages)
if not passage or len(passage.encode("utf-16-le")) > 40000:
    sys.exit(1)
sys.stdout.buffer.write(passage.encode("utf-8"))

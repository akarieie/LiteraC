# Original silence fixtures

These are base64-encoded MP4/M4A files generated locally, not student
recordings.

```bash
ffmpeg -f lavfi -i anullsrc=r=16000:cl=mono -t 1 -c:a aac -b:a 32k -movflags +faststart silence-1s.m4a
ffmpeg -f lavfi -i anullsrc=r=16000:cl=mono -t 181 -c:a aac -b:a 32k -movflags +faststart silence-181s.m4a
```

The duration-bypass tests shorten headers (and, separately, sample timestamps)
without changing encoded payloads. The validator must reject these forged long
files. Synthetic fixture helpers exercise structural boundaries only; the
gateway does not decode arbitrary AAC samples or establish who spoke.

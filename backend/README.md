# Teacher quiz generator

Use a Groq free-plan account and an HTTPS Python server. Firebase Spark can stay on its current plan. Hosting may have separate costs. Only the server needs GROQ_API_KEY. Use a private test service with a limited audience while testing. LiteraC permits self-registration as a teacher, so enforce a request limit at your hosting proxy before opening access broadly.

## Run the server

From the repository root on Windows with Python 3.11+ and PowerShell:

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r backend/requirements.txt
if (!(Test-Path backend/.env)) { Copy-Item backend/.env.example backend/.env }
notepad.exe backend/.env
```

Paste your new key after `GROQ_API_KEY=` in `backend/.env`, save, then start the server. Restart it after editing the file. An existing environment variable takes precedence. Git ignores the local file. Keep `backend/.env.example` blank.

```powershell
.\.venv\Scripts\python.exe -m uvicorn app:app --app-dir backend --host 127.0.0.1 --port 8000
```

Create a key at https://console.groq.com/keys. Expose port 8000 through a trusted HTTPS reverse proxy or deploy the backend folder to a Python host using `python -m uvicorn app:app --host 0.0.0.0 --port $PORT` from that folder. Set GROQ_API_KEY in the host's secrets. Use a dedicated HTTPS origin with /extract and /generate at its root. Limit request bodies to 5 MB and allow 60 seconds for generation. Avoid logging request bodies and Authorization headers.

The server defaults to Firebase project reading-1eb24. Override FIREBASE_PROJECT_ID for a different project. Deploy LiteraC's existing Firestore rules first. The server reads users/{uid} using the caller's Firebase ID token. It relies on the owner-only get rule and immutable role. Keep those rules in place. No service account is needed.

## Build and try it

Run the existing Android bootstrap, then replace the example origin with your server's URL:

```sh
bash tool/bootstrap.sh
flutter run --dart-define=QUIZ_API_URL=https://quiz.example.org
```

For the manual Firebase APK workflow, include the public QUIZ_API_URL string in config/reading-1eb24.json alongside its existing settings. Keep the Groq secret exclusively on the server. Rebuild after changing the URL.

1. Sign in with a connected adult teacher account. Open Create reading material, enter a title and select grade and difficulty.
2. Paste a short story into Passage or choose Import PDF. Import sends a text PDF to the server (5 MB, 30 pages, 20,000 characters maximum). Scanned pages require separate OCR. Successful import replaces the passage and clears old questions. Review extracted text for reading order.
3. Choose 1–50 questions (default 5). Select Generate questions and confirm. LiteraC requests up to five at a time. After a rate limit it waits one minute and retries once per batch. To resume in the same editor, keep the passage, grade, difficulty and count unchanged and tap Generate again. Closing the editor discards partial generation. Only the passage, grade and difficulty go to Groq. Use material you can share and omit student details. A successful response replaces the questions. Rate limits can require a shorter excerpt or a later retry.
4. Check all prompts, three choices per question, keys, skills and explanations. Edit any field, save a draft or preview, then publish manually. Students use the normal quiz flow.

## Verification

Install reportlab for test PDFs, then run `python -m unittest discover -s backend -v`. These tests simulate Firebase and Groq. Run `flutter test` for the client. For a live smoke test, import a two-page story, edit a generated option and key, reopen the saved draft and check the preview before publishing. Cancel replacement and try an invalid PDF to verify draft preservation.

## Publishing more than ten questions

Deploy the updated Firestore rules before distributing the new app. Run the Firestore emulator tests first. From the repository root, use `firebase deploy --only firestore:rules --project reading-1eb24` after checking for any console-only rule changes. For each additional group of up to ten questions, the publish batch writes a private validation marker under the material. This adds up to four writes per published material. Each marker checks the corresponding questions and keys in the same atomic batch. Existing quizzes keep their original format.

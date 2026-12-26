import io
import json
import unittest
from unittest.mock import patch

import httpx
from fastapi.testclient import TestClient
from reportlab.pdfgen.canvas import Canvas

from app import app

client = TestClient(app)
headers = {"Authorization": "Bearer test", "X-Firebase-Uid": "teacher1"}
story = {"passage": "Lina brought her book.", "grade": 7, "difficulty": "Developing"}


def response(data, status=200):
    return httpx.Response(status, json=data, request=httpx.Request("GET", "https://example.org"))


class QuizTests(unittest.TestCase):
    def setUp(self):
        profile = patch("app.httpx.get")
        self.profile = profile.start()
        self.addCleanup(profile.stop)
        self.profile.return_value = response({"fields": {"role": {"stringValue": "teacher"}}})

    def test_permissions(self):
        self.assertEqual(client.post("/generate", json=story).status_code, 401)
        self.profile.return_value = response({"fields": {"role": {"stringValue": "student"}}})
        for path in ["/generate", "/extract"]:
            self.assertEqual(client.post(path, headers=headers, json=story).status_code, 403)
        self.profile.return_value = response({}, 403)
        self.assertEqual(client.post("/generate", headers=headers, json=story).status_code, 403)

    def test_pdf(self):
        data = io.BytesIO()
        pdf = Canvas(data)
        pdf.drawString(50, 600, story["passage"])
        pdf.save()
        result = client.post("/extract", headers=headers, content=data.getvalue())
        self.assertEqual(result.json(), {"passage": story["passage"]})
        for bad in [b"abc", b"%PDF-broken", b"x" * 5242881]:
            self.assertIn(client.post("/extract", headers=headers, content=bad).status_code, [413, 422])

    @patch.dict("os.environ", {"GROQ_API_KEY": "fake"}, clear=True)
    @patch("app.httpx.AsyncClient.post")
    def test_generation(self, post):
        questions = [dict(prompt=f"Question {i}", options=["A", "B", "C"], key=1,
                          explanation="Evidence", skill="Inference") for i in range(5)]
        def generate():
            content = json.dumps({"questions": questions})
            post.return_value = response({"choices": [{"message": {"content": content}}]})
            return client.post("/generate", headers=headers, json=story)

        self.assertEqual(generate().json(), {"questions": questions})
        self.assertEqual(json.loads(post.call_args.kwargs["json"]["messages"][1]["content"]), story)
        for options in [["A", "B"], ["A", "a", "C"], ["A", "B", "C", "D"]]:
            questions[0]["options"] = options
            self.assertEqual(generate().status_code, 502)
        questions[0].update(options=["A", "B", "C"], key=3)
        self.assertEqual(generate().status_code, 502)
        post.return_value = response({}, 429)
        self.assertEqual(client.post("/generate", headers=headers, json=story).status_code, 429)

    @patch.dict("os.environ", {"GROQ_API_KEY": "fake"}, clear=True)
    @patch("app.httpx.AsyncClient.post")
    def test_question_counts(self, post):
        async def reply(url, **kwargs):
            messages = kwargs["json"]["messages"]
            start = len(json.loads(messages[1]["content"]).get("previous", []))
            count = int(messages[0]["content"].split("exactly ")[1].split()[0])
            items = [dict(prompt=f"Question {start+i}", options=["A", "B", "C"],
                          key=0, explanation="Evidence", skill="Main idea")
                     for i in range(count)]
            return response({"choices": [{"message": {"content": json.dumps({"questions": items})}}]})

        post.side_effect = reply
        for count in [0, -1, 51, 1.5, True, "20"]:
            result = client.post("/generate", headers=headers, json={**story, "count": count})
            self.assertEqual(result.status_code, 422)
        post.assert_not_called()
        for count in [1, 7, 20, 49, 50]:
            result = client.post("/generate", headers=headers, json={**story, "count": count})
            self.assertEqual(result.status_code, 200)
            self.assertEqual(len({q["prompt"] for q in result.json()["questions"]}), count)
        result = client.post("/generate", headers=headers,
                             json={**story, "count": 2, "previous": ["A"] * 49})
        self.assertEqual(result.status_code, 422)

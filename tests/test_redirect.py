"""接口让请求跳到别家时要停下，不能把令牌带过去。用本机的假服务器实际发请求。"""
import http.server
import os
import re
import threading
import unittest
import urllib.error
import urllib.request
from unittest import mock

import parser_case  # noqa: F401  先换好临时文件夹，再加载脚本

import fetch_common

SECRETS = {"Authorization": "Bearer fake-token", "Cookie": "session=fake-cookie"}
SCRIPTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts")

# 原网址、跳到哪里、算不算同一家
SITES = [
    ("https://api.example.com/a", "https://api.example.com/b", True),
    ("https://example.com/a", "https://www.example.com/a", True),
    ("https://www.example.com/a", "https://example.com/a", True),
    ("https://example.com/a", "https://api.example.com/a", True),
    ("https://EXAMPLE.com/a", "https://example.com/a", True),
    ("https://example.com/a", "https://evil.com/a", False),
    ("https://example.com/a", "https://example.com.evil.com/a", False),
    ("https://example.com/a", "https://notexample.com/a", False),
    ("https://example.com/a", "https://example.com@evil.com/a", False),
    ("https://example.com/a", "https://evil.com/?https://example.com", False),
    ("https://example.com/a", "http://example.com/a", False),
    ("https://example.com/a", "https://example.com:8443/a", False),
    ("https://example.com/a", "https://example.com:bad/a", False),
    ("https://api.example.com/a", "https://example.com/a", False),
    ("https://example.com/a", "https:///a", False),
]


class SameSiteTest(unittest.TestCase):
    def test_sites(self):
        for old, new, same in SITES:
            with self.subTest(new):
                self.assertEqual(fetch_common._same_site(old, new), same)


class RedirectTest(unittest.TestCase):
    def setUp(self):
        # 有的电脑开着代理，本机的假服务器不能走代理
        for p in (mock.patch.dict(os.environ, {"no_proxy": "*"}), mock.patch.object(fetch_common, "failures", [])):
            p.start()
            self.addCleanup(p.stop)
        self.arrived = []

    def serve(self, target=None, code=302):
        """有 target 就跳过去，没有就记下收到的请求头，返回 {}。"""
        arrived = self.arrived

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if target and self.path == "/start":
                    self.send_response(code)
                    self.send_header("Location", target)
                    self.end_headers()
                    return
                arrived.append(dict(self.headers))
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"{}")

            do_POST = do_GET

            def log_message(self, *args):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return f"http://127.0.0.1:{server.server_port}"

    def test_token_does_not_follow_to_another_site(self):
        other = self.serve()
        for code in (301, 302, 303, 307):
            for method, body in (("GET", None), ("POST", b"{}")):
                with self.subTest(code=code, method=method):
                    start = self.serve(other + "/stolen", code) + "/start"
                    with self.assertRaises(urllib.error.HTTPError) as caught:
                        fetch_common._http_json(start, headers=SECRETS, method=method, body=body)
                    caught.exception.close()
        self.assertEqual(self.arrived, [])

    def test_plain_urlopen_is_covered_too(self):
        start = self.serve(self.serve() + "/stolen") + "/start"
        with self.assertRaises(urllib.error.HTTPError) as caught:
            urllib.request.urlopen(urllib.request.Request(start, headers=SECRETS), timeout=5)
        caught.exception.close()
        self.assertEqual(self.arrived, [])

    def test_same_site_still_works(self):
        self.assertEqual(fetch_common._http_json(self.serve("/moved") + "/start", headers=SECRETS), {})
        self.assertEqual(self.arrived[0]["Authorization"], SECRETS["Authorization"])

    def test_log_has_no_address_or_token(self):
        start = self.serve(self.serve() + "/stolen") + "/start"
        try:
            fetch_common._http_json(start, headers=SECRETS)
        except urllib.error.HTTPError as e:
            fetch_common.failed("kimi:", e)
            e.close()
        self.assertEqual(fetch_common.failures, ["http 302"])


class EveryRequestTest(unittest.TestCase):
    def test_scripts_that_send_requests_load_the_rule(self):
        for name in sorted(n for n in os.listdir(SCRIPTS) if n.endswith(".py")):
            with open(os.path.join(SCRIPTS, name), encoding="utf-8") as f:
                code = f.read()
            if "urlopen(" in code and name != "fetch_common.py":
                with self.subTest(name):
                    self.assertRegex(code, r"(?m)^from fetch_common import")
            self.assertIsNone(re.search(r"import requests|http\.client", code), name)


if __name__ == "__main__":
    unittest.main()

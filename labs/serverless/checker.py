"""Checks that LinkUp is alive. Runs on AWS Lambda every 5 minutes."""
import json
import os
import time
import urllib.request

import boto3


def is_alive(url: str) -> tuple[bool, str]:
    start = time.monotonic()
    try:
        with urllib.request.urlopen(url, timeout=8) as reply:
            data = json.load(reply)
            took = round((time.monotonic() - start) * 1000)
            return data.get("status") == "ok", f"answered in {took} ms"
    except Exception as problem:  # any failure at all means "not alive"
        return False, f"{type(problem).__name__}: {problem}"


def handler(event, context):
    url = os.environ["HEALTH_URL"]
    alive, detail = is_alive(url)
    if not alive:  # try once more, so one lost packet doesn't wake you up
        time.sleep(3)
        alive, detail = is_alive(url)
    print(json.dumps({"url": url, "alive": alive, "detail": detail}))
    if not alive:
        boto3.client("sns").publish(
            TopicArn=os.environ["TOPIC_ARN"],
            Subject="LinkUp is down",
            Message=f"{url} did not answer.\n{detail}",
        )
    return {"alive": alive, "detail": detail}

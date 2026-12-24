import time


def retry(action, tries=4, first_wait=1.0):
    """Runs action(). If it fails, waits 1, 2, 4... seconds and tries again."""
    for attempt in range(1, tries + 1):
        try:
            return action()
        except Exception as problem:
            if attempt == tries:
                raise                      # give up and show the real error
            wait = first_wait * 2 ** (attempt - 1)
            print(f"Try {attempt} failed ({problem}). Waiting {wait} s")
            time.sleep(wait)

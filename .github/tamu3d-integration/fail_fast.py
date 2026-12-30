"""Run a Godot test with its existing deadline, stopping on engine errors.
Preserve stdout and nonzero exit; terminate the entire xvfb/Godot process group.
"""
import os, subprocess, signal, sys, re
bad = re.compile(r"SCRIPT ERROR|Parse Error|Compile Error|SHADER ERROR|INTEGRATION_FAIL|WIDE_FAIL ")
p = subprocess.Popen(sys.argv[1:], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                     text=True, bufsize=1, start_new_session=True)
def stop():
    try:
        os.killpg(p.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        p.wait(timeout=5)
    except subprocess.TimeoutExpired:
        os.killpg(p.pid, signal.SIGKILL)
        p.wait()
try:
    for line in p.stdout:
        print(line, end="", flush=True)
        if bad.search(line):
            stop()
            sys.exit(1)
    sys.exit(p.wait())
finally:
    if p.poll() is None:
        stop()

"""Install a real pinned ONNX model and exercise it from the packaged UI."""
import subprocess

app = "Lumo.app/Contents/MacOS/lumo"
subprocess.run([app, "--install-smoke-model"], check=True, timeout=420)
subprocess.run([app, "--lumo-smoke-test"], check=True, timeout=90)

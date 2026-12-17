"""Check that the running application's Docker settings have expected ceilings."""
import json
import sys

container, = json.load(sys.stdin)
host = container["HostConfig"]
assert container["Config"]["User"] not in ("", "root", "0")
assert host["ReadonlyRootfs"]
assert host["Memory"] == 512 * 1024 * 1024
assert host["MemorySwap"] == host["Memory"]
assert host["PidsLimit"] == 256
assert "ALL" in host["CapDrop"]
assert any(option.startswith("no-new-privileges") for option in host["SecurityOpt"])
assert "/tmp" in host["Tmpfs"]
print("Application guardrails verified")

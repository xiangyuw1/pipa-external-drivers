import hashlib
import sys
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

here = Path(__file__).resolve().parent
project = here.parents[1]
original = project / "codec-build/composer/composer.elf"
output = project / "dist/hdr-module/pipa-mode11"
stock_hash = "ec68b112734b45fdaa085947437bf3eb41462c019232b679ca697e16d80a8aca"
trial_hash = "849e9a662395f75e9e0d321a0552013116f707e0ce33fd298e4b14845eaabadc"
table = 0xBE09
offset = table + 11


def digest(data):
    return hashlib.sha256(data).hexdigest()


def build(stock):
    if digest(stock) != stock_hash:
        raise ValueError("Unexpected stock Composer SHA-256")
    trial = bytearray(stock)
    trial[offset] = stock[table + 10]
    if digest(trial) != trial_hash:
        raise ValueError("Unexpected trial Composer SHA-256")
    if [index for index, pair in enumerate(zip(stock, trial)) if pair[0] != pair[1]] != [offset]:
        raise ValueError("Expected exactly one byte to change")
    print(f"Offset {offset:#x}  {stock[offset]:#04x} -> {trial[offset]:#04x}")
    print("Mode   Stock branch   Trial branch")
    for mode in range(14):
        before = 0x39C90 + 4 * stock[table + mode]
        after = 0x39C90 + 4 * trial[table + mode]
        if after != (0x39CF4 if mode == 11 else before):
            raise ValueError(f"Unexpected branch for mode {mode}")
        print(f"{mode:4}   {before:#012x}   {after:#012x}")
    return bytes(trial)


if __name__ == "__main__":
    if len(sys.argv) > 1:
        original = Path(sys.argv[1])
    if len(sys.argv) > 2:
        output = Path(sys.argv[2])
    if original.resolve() == (output / "composer-mode11.elf").resolve():
        raise ValueError("Keep the stock ELF separate")
    payload = build(original.read_bytes())
    files = {name: (here / name).read_bytes() for name in ("trial.sh", "device.sh", "README.md")}
    files["composer-mode11.elf"] = payload
    for checksum in (stock_hash, trial_hash):
        if checksum.encode() not in files["device.sh"]:
            raise ValueError("Device checksums disagree with the build")
    files["SHA256SUMS"] = "".join(f"{digest(data)}  {name}\n" for name, data in files.items()).encode()
    output.mkdir(parents=True, exist_ok=True)
    archive = output.with_suffix(".zip")
    with ZipFile(archive, "w", ZIP_DEFLATED) as package:
        for name, data in files.items():
            mode = 0o755 if name.endswith(".sh") else 0o644
            path = output / name
            path.write_bytes(data)
            path.chmod(mode)
            entry = ZipInfo(f"pipa-mode11/{name}")
            entry.create_system = 3
            entry.external_attr = (0o100000 | mode) << 16
            package.writestr(entry, data, compress_type=ZIP_DEFLATED)
    print(f"{digest(payload)}  {output / 'composer-mode11.elf'}")
    print(f"{digest(archive.read_bytes())}  {archive}")

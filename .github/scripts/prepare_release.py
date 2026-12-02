#!/usr/bin/env python3
"""Package an existing, verified iOS build with its matching release sources."""

import argparse
import hashlib
import json
import pathlib
import plistlib
import re
import shutil
import subprocess
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def git(*arguments):
    return subprocess.check_output(["git", *arguments], cwd=ROOT).decode("utf-8").strip()


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify(tag, ipa):
    require(re.fullmatch(r"v\d+\.\d+(?:\.\d+)?", tag), "Expected a version tag such as v1.9")
    release = ROOT / "releases" / tag
    metadata = json.loads((release / "BUILD-INFO.json").read_text(encoding="utf-8"))
    require(tag == "v" + metadata["version"], "Tag does not match the app version")
    require(re.fullmatch(r"[0-9a-f]{40}", metadata["commit"]), "Invalid build source commit")
    subprocess.run(["git", "merge-base", "--is-ancestor", metadata["commit"], "HEAD"], cwd=ROOT, check=True)
    # A release may add documentation/tooling without rebuilding an unchanged app.
    # Every input used by the application build must still match its tested commit.
    application_inputs = ["CrCmd.DPCC", "CrCmd DPCC.xcodeproj", "Config", "Resources", "Tools", "Tests",
                          ".gitattributes", ".github/workflows/build-ios.yml"]
    changed = git("diff", "--name-only", metadata["commit"], "HEAD", "--", *application_inputs)
    require(not changed, "Application inputs differ from the verified build: " + changed)
    require(ipa.is_file(), "IPA is missing")
    require(ipa.stat().st_size == metadata["ipaBytes"] and sha256(ipa) == metadata["ipaSHA256"],
            "IPA does not match the tested build digest/size")
    with zipfile.ZipFile(ipa) as archive:
        require(archive.testzip() is None, "Corrupt IPA archive")
        candidates = [n for n in archive.namelist() if n.startswith("Payload/")
                      and n.count("/") == 2 and n.endswith(".app/Info.plist")]
        require(len(candidates) == 1, "Expected exactly one app Info.plist")
        info = plistlib.loads(archive.read(candidates[0]))
        require(info["CFBundleShortVersionString"] == metadata["version"]
                and info["CFBundleVersion"] == metadata["build"]
                and info["CFBundleIdentifier"] == metadata["bundleID"], "IPA version or identifier mismatch")
        require(info.get("NSMotionUsageDescription") and info.get("NSPhotoLibraryAddUsageDescription"),
                "Missing sensor/Photos usage descriptions")
        bundle = candidates[0].rsplit("/", 1)[0] + "/PhotoLooks.bundle/"
        catalog = json.loads(archive.read(bundle + "Catalog.json"))
        require(len(catalog["looks"]) == metadata["builtInLUTs"], "Missing bundled looks")
        for look in catalog["looks"]:
            require(hashlib.sha256(archive.read(bundle + look["filename"])).hexdigest() == look["sha256"],
                    "LUT integrity mismatch: " + look["filename"])
        for name in ("LICENSE.txt", "UPSTREAM-README.txt", "FUJI-RECIPE-CONVERTER-LICENSE.txt"):
            require(archive.read(bundle + name) == (ROOT / "Resources/PhotoLooks.bundle" / name).read_bytes(),
                    "Bundled license mismatch: " + name)
        if metadata.get("portraitAlgorithmVersion"):
            name = "YUCI-HIGH-PASS-LICENSE.txt"
            require(archive.read(bundle + name) == (ROOT / "Tools/Vendor/YUCIHighPassSkinSmoothing/LICENSE").read_bytes(),
                    "Missing original MIT notice for portrait detail masking")
    return release, metadata


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("ipa", type=pathlib.Path)
    parser.add_argument("--output", type=pathlib.Path, default=ROOT / "build/release")
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()
    release, metadata = verify(args.tag, args.ipa)
    if args.verify_only:
        print("PASS: tested IPA digest, metadata, LUTs/licenses and matching application sources")
        return
    output = args.output.resolve()
    require(output.is_relative_to((ROOT / "build").resolve()), "Output must be inside this repository's build folder")
    require(not output.exists() or not any(output.iterdir()), "Use an empty release output directory")
    output.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(args.ipa, output / ("ZVE10Monitor-" + args.tag + "-unsigned.ipa"))
    source = output / ("zve10-monitor-ios-" + args.tag + "-source.zip")
    prefix = "zve10-monitor-ios-" + args.tag + "/"
    # Keep source ZIP bytes independent of a Windows checkout's CRLF policy.
    subprocess.run(["git", "-c", "core.autocrlf=false", "-c", "core.eol=lf", "archive", "--format=zip", "--prefix=" + prefix,
                    "--output=" + str(source), "HEAD"], cwd=ROOT, check=True)
    with zipfile.ZipFile(source) as archive:
        require(archive.testzip() is None, "Corrupt source archive")
        for name in ("README.md", "LICENSE", "NOTICE", "UPSTREAM-README.md", "THIRD-PARTY-NOTICES.md",
                     "CrCmd DPCC.xcodeproj/project.pbxproj", ".github/workflows/build-ios.yml"):
            require(prefix + name in archive.namelist(), "Missing source/attribution file: " + name)
        original = subprocess.check_output(["git", "show", metadata["upstreamBaseCommit"] + ":README.md"], cwd=ROOT)
        require(archive.read(prefix + "UPSTREAM-README.md") == original, "Original upstream README was changed")
    metadata["releaseTag"] = args.tag
    metadata["releaseSourceCommit"] = git("rev-parse", "HEAD")
    (output / "BUILD-INFO.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    for src, dst in [(release / "BUILD-CHECKS.txt", "BUILD-CHECKS.txt"), (ROOT / "LICENSE", "LICENSE.txt"),
                     (ROOT / "NOTICE", "NOTICE.txt"), (ROOT / "THIRD-PARTY-NOTICES.md", "THIRD-PARTY-NOTICES.md")]:
        shutil.copyfile(src, output / dst)
    checksums = "".join(sha256(p) + "  " + p.name + "\n" for p in sorted(output.iterdir()) if p.is_file())
    (output / "SHA256SUMS.txt").write_text(checksums, encoding="utf-8", newline="\n")
    print("PASS: prepared", len(list(output.iterdir())), "release assets with matching sources and original attribution")


if __name__ == "__main__":
    main()

# -*- mode: python ; coding: utf-8 -*-
"""PyInstaller spec for Siliwave.app. Build it with ./build.sh."""

import runpy

from PyInstaller.utils.hooks import collect_data_files, copy_metadata

brand = runpy.run_path(f"{SPECPATH}/../src/wowfish/brand.py")
name, version = brand["NAME"], brand["VERSION"]

a = Analysis(
    ["gui_entry.py"],
    # build/clean: the module of Python that names the folder of whoever builds, without it
    pathex=["../build/clean", "../src"],
    datas=[
        *copy_metadata("wowfish"),  # importlib.metadata.version("wowfish") needs it
        *collect_data_files("soundcard"),  # it reads bundled *.py.h headers at import
        ("../src/wowfish/assets/default_config", "wowfish/assets"),
        ("../src/wowfish/assets/clips", "wowfish/assets/clips"),
        ("../src/wowfish/assets/interact_icon", "wowfish/assets/interact_icon"),
        (f"../src/wowfish/assets/{name}.icns", "wowfish/assets"),
        ("../LICENSE", "."),
        ("../THIRD-PARTY.md", "."),
        ("licenses", "licenses"),  # of what is built into OpenCV; build.sh adds the others
        ("../build/licenses", "licenses"),
    ],
    excludes=["matplotlib", "torch", "torchvision", "tkinter", "PIL", "pytest", "yaml", "setuptools"],
)
exe = EXE(
    PYZ(a.pure), a.scripts, [], exclude_binaries=True, name=name, console=False, upx=False,
    target_arch="arm64",
)  # fmt: skip
files = COLLECT(exe, a.binaries, a.datas, name=name, upx=False)
app = BUNDLE(
    files,
    name=f"{name}.app",
    icon=f"../src/wowfish/assets/{name}.icns",
    bundle_identifier=brand["BUNDLE_ID"],
    version=version,
    info_plist={
        "CFBundleDevelopmentRegion": "en",
        "CFBundleLocalizations": ["en", "ru"],
        "LSMinimumSystemVersion": "14.0",
        "LSApplicationCategoryType": "public.app-category.utilities",
        "NSHumanReadableCopyright": "MIT License",
        "NSAudioCaptureUsageDescription": "To hear the splash in the game's sound. / Чтобы слышать "
        "всплеск в звуке игры.",
        "NSMicrophoneUsageDescription": "To hear the splash in the game's sound, which comes "
        "through BlackHole. / Чтобы слышать всплеск в звуке игры, который идёт через BlackHole.",
    },
)

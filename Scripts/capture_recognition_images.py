#!/usr/bin/env python3
"""Preserve opted-in Vision input captures before a recipe deletes its simulator."""

import shutil
import sys
from pathlib import Path
from uuid import UUID


device, output = sys.argv[1:]
UUID(device)
containers = (
    Path.home()
    / "Library/Developer/CoreSimulator/Devices"
    / device
    / "data/Containers/Data/Application"
)
images = sorted(containers.glob("*/Library/Caches/MBNotesRecognitionDiagnostics/*.png"))
if images:
    destination = Path(output)
    destination.mkdir(parents=True, exist_ok=True)
    for image in images:
        shutil.copyfile(image, destination / image.name)
    print("Actual recognition input captures:", len(images))

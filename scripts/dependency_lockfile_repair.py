"""Identify the pinned pnpm diagnostics that allow explicit lockfile repair."""
import os
import re
import subprocess
from pathlib import Path


def dependency_install_command(root, mode):
    command = ["corepack", "pnpm", "install", "--lockfile-only", "--ignore-scripts", *mode]
    pin = os.environ.get("LYB_DATA_ONLY_PNPM_PIN")
    if pin is None:
        return command
    if not re.fullmatch(r"pnpm@\d+\.\d+\.\d+(?:\+sha(?:224|256|384|512)\.[a-f0-9]+)?", pin):
        raise ValueError("automated repair requires the exact trusted pnpm pin")
    executables = [os.environ.get("LYB_TRUSTED_NODE", ""), os.environ.get("LYB_TRUSTED_COREPACK", "")]
    if not all(Path(path).is_absolute() and Path(path).is_file() for path in executables):
        raise ValueError("automated repair requires absolute trusted tool paths")
    policy = Path(os.environ.get("LYB_TRUSTED_POLICY", ""))
    trusted = Path(os.environ.get("LYB_TRUSTED_ROOT", ""))
    if not policy.is_absolute() or not policy.is_file() or not trusted.is_absolute() or not trusted.is_dir():
        raise ValueError("automated repair requires its trusted configuration policy")
    subprocess.run([executables[0], str(policy), "--check", str(trusted), str(root)], check=True)
    return [*executables, pin, "install", "--lockfile-only", "--ignore-scripts", "--ignore-pnpmfile",
            "--config.manage-package-manager-versions=false", "--config.userconfig=/dev/null", "--config.globalconfig=/dev/null",
            "--config.lockfile-dir=" + str(Path(root).resolve()), *mode]


def dependency_lockfile_refresh_allowed(output):
    errors = [line.split(maxsplit=1) for line in output.splitlines() if line.strip().startswith("ERR_PNPM_")]
    if len(errors) != 1:
        return False
    code, *message = errors[0]
    return code == "ERR_PNPM_OUTDATED_LOCKFILE" or (
        code == "ERR_PNPM_LOCKFILE_CONFIG_MISMATCH" and message == [
            'Cannot proceed with the frozen installation. The current "overrides" '
            "configuration doesn't match the value found in the lockfile"
        ]
    )

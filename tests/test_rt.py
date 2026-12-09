import copy
import importlib.machinery
import importlib.util
import unittest
from pathlib import Path

PATH = Path(__file__).resolve().parents[1] / "rt" / "rt"
loader = importlib.machinery.SourceFileLoader("rt_launcher", str(PATH))
spec = importlib.util.spec_from_loader(loader.name, loader)
rt = importlib.util.module_from_spec(spec)
loader.exec_module(rt)

RUN = "/run/rt-test"
BASE = {
    "schema": 1,
    "name": "test",
    "cpus": 4,
    "memory_mib": 4096,
    "firmware": {"secure_boot": True},
    "tpm": True,
    "disks": [{"path": "/vm/disks/os.qcow2", "bus": "nvme"}],
    "cdroms": [{"path": "/media/0", "boot": True}],
    "graphics": {"mode": "neptune", "hostmem_mib": 4096,
                 "render_node": "/dev/dri/renderD128"},
    "network": {"mode": "user", "model": "e1000e"},
    "display": {"spice": True},
    "extra_args": ["-S"],
}


class QemuArgsTest(unittest.TestCase):
    def test_neptune(self):
        args = rt.qemu_args(copy.deepcopy(BASE), RUN)
        self.assertIn("virtio-vga-gl,blob=true,venus=on,neptune=true,hostmem=4096M,event_idx=on,"
                      "xres=1920,yres=1080,refresh_rate=60000", args)
        self.assertTrue(any("gl=on,rendernode=/dev/dri/renderD128" in a for a in args))
        self.assertTrue(any(a.startswith(f"unix=on,addr={RUN}/spice.sock,gl=") for a in args))
        self.assertIn(f"unix:{RUN}/qmp.sock,server=on,wait=off", args)
        self.assertIn("if=pflash,format=raw,readonly=on,"
                      "file=/usr/share/edk2/ovmf/OVMF_CODE.secboot.fd", args)
        self.assertIn("tpm-tis,tpmdev=tpm0", args)
        self.assertIn("nvme,drive=disk0,serial=rt0", args)
        self.assertIn("ide-cd,drive=cd0,bootindex=1", args)
        self.assertIn("qemu-xhci", args)
        self.assertIn("user,id=net0", args)
        self.assertEqual(args[-1], "-S")

    def test_basic(self):
        spec = copy.deepcopy(BASE)
        spec["firmware"]["secure_boot"] = False
        spec["tpm"] = False
        spec["graphics"] = {"mode": "basic"}
        spec["extra_args"] = []
        args = rt.qemu_args(spec, RUN)
        self.assertIn("virtio-vga,xres=1920,yres=1080,refresh_rate=60000", args)
        spec["graphics"] = {"mode": "basic", "refresh_hz": 164.833}  # fractional: match the host panel exactly
        rt.validate(spec)
        self.assertIn("virtio-vga,xres=1920,yres=1080,refresh_rate=164833", rt.qemu_args(spec, RUN))
        spec["graphics"] = {"mode": "basic"}
        self.assertFalse(any("virtio-vga-gl" in arg for arg in args))
        self.assertIn("none", args[args.index("-display") + 1:][:1])
        self.assertIn("if=pflash,format=raw,readonly=on,"
                      "file=/usr/share/edk2/ovmf/OVMF_CODE.fd", args)
        self.assertNotIn("tpm-tis,tpmdev=tpm0", args)
        self.assertTrue(any(a.startswith(f"unix=on,addr={RUN}/spice.sock,gl=") for a in args))

    def test_rejects_disk_outside_vm(self):
        spec = copy.deepcopy(BASE)
        spec["disks"][0]["path"] = "/etc/passwd"
        with self.assertRaises(rt.Fail):
            rt.qemu_args(spec, RUN)

    def test_rejects_schema_2(self):
        spec = copy.deepcopy(BASE)
        spec["schema"] = 2
        with self.assertRaises(rt.Fail):
            rt.qemu_args(spec, RUN)

    def test_virtio_disk(self):
        spec = copy.deepcopy(BASE)
        spec["disks"][0]["bus"] = "virtio"
        args = rt.qemu_args(spec, RUN)
        self.assertIn("virtio-blk-pci,drive=disk0,serial=rt0", args)


if __name__ == "__main__":
    unittest.main()

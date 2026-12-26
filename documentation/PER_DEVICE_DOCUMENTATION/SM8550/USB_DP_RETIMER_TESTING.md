# SM8550 Type-C DP Retimer Verification

## Purpose
Verify that plugging a USB-C DisplayPort/HDMI hub into a board using the
`nb7vpq904m` redriver with PMIC GLINK altmode no longer hard-resets the device and
routes both USB 3.x SuperSpeed and DisplayPort lanes correctly.

## Steps
1. Disconnect the USB-C hub and boot to userspace.
2. Check redriver mode before plug-in:
   `i2cget -y -f 0 0x1c 0x00 b` (USB mode: bits [3:1] equal to 5).
3. Connect the USB-C DP/HDMI hub and observe for 10 seconds without rebooting.
4. Check port state and retimer mode:
   `cat /sys/class/typec/port0/data_role /sys/class/typec/port0/orientation`
   `cat /sys/class/drm/card0-DP-1/status`
   `i2cget -y -f 0 0x1c 0x00 b`
   - CC1 (`normal`): `0x00` bits [3:1] equal to 1 (`OP_MODE` 1).
   - CC2 (`reverse`): `0x00` bits [3:1] equal to 0 (`OP_MODE` 0).
5. Enumerate hub USB devices: `lsusb -t`
6. Check link training and kernel log:
   `cat /sys/kernel/debug/dri/0/DP-1/dp_debug`
   `dmesg | grep -E 'link training|DP display prepare failed|panic|BUG'`

## Expected results / pass criteria
- Device stays up after connecting the hub; no hard reset or unclean filesystem recovery.
- Type-C `data_role` ends at `[host]` with PD `usb_power_delivery`.
- Both USB2 hub and USB3 SuperSpeed hub are enumerated on the Type-C USB buses.
- `card0-DP-1` reports `connected` and external display shows output without
  `link training #1 on phy 0 failed` or `max v_level reached` errors.

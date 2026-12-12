# Device and settings compatibility

## USB devices

| Model | Hardware testing |
| --- | --- |
| ShuttleXpress | Tested on Intel and Apple silicon Macs |
| ShuttlePRO v2 | Tested on Intel and Apple silicon Macs |
| ShuttlePRO v1 | Support included. Physical-device testing is pending. |

The ShuttleXpress and ShuttlePRO v2 report formats and button bits were cross-checked against hardware HID descriptors and community drivers. [OpenContourShuttle](https://github.com/EMATech/OpenContourShuttle) · [shuttle_pro_v2_driver](https://github.com/Twix166/shuttle_pro_v2_driver)

ShuttlePRO v1 support uses the five-byte report format documented by LinuxCNC and the USB IDs listed by Kdenlive. [LinuxCNC shuttle driver](https://github.com/LinuxCNC/linuxcnc/blob/master/src/hal/user_comps/shuttle.c) · [Kdenlive device table](https://github.com/KDE/kdenlive/blob/master/src/lib/external/media_ctrl/mediactrl.c#L237-L245)

## Settings files

| Format | Extension | Encoding |
| --- | --- | --- |
| Shuttle OSS Backup | `.contourshuttle` | JSON |
| Contour Shuttle (v4) | `.shuttleSettings` | Binary property list |
| Contour Design Multimedia (v5) | `.contourmmcfgm` | JSON |

ShuttlePRO v1 mappings import and export in the native and Contour v4 formats. Exporting to v5 skips v1 mappings. Importing v1-specific mappings from official v5 files remains unverified.

Supported Contour actions include application launches, clicks, scrolling, system keys, typing, modifier holds, profile switches, and macro groups. Application launch actions use `.app` bundles. The import reports executable commands with arguments and unsupported vendor-specific actions. Imports translate the Contour v4 scroll-wheel mode and v5 continuous scrolling zones to **Smooth Scroll**.

Use a Shuttle OSS Backup to preserve combinations and other mappings that vendor formats omit. Contour v4 also omits nonadjacent shuttle transitions. Check the omission report after a vendor-format export.

See the user guide for [import and export steps](UserGuide.md#import-and-export-configurations) and [Ulanzi Studio preset support](UserGuide.md#import-a-ulanzi-studio-preset).

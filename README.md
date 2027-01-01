# isproj

A Peltier cooler with a fan, driven by an ESP32-C3, with an on-device LVGL screen and an iOS app that controls it over Bluetooth LE.

## Layout

| Path | Contents |
| --- | --- |
| `src/app` | Cooler logic, settings, remote protocol and LVGL UI, shared by firmware and simulator |
| `src/esp32` | Board code: PWM outputs, display, BLE, storage |
| `src/sim` | SDL desktop simulator |
| `include` | Pin and timing configuration |
| `ios` | SwiftUI app, tests and 3D art |

## Firmware

Needs [PlatformIO](https://platformio.org). Pins are set in `include/app_config.h`.

| Signal | GPIO |
| --- | --- |
| TFT SCLK / MOSI / CS / DC / RST | 6 / 7 / 10 / 3 / 1 |
| Fan gate | 5 |
| Peltier gate | 4 |
| Button | 9 |

The display is 172 x 320.

```sh
pio run -e esp32-c3-devkitm-1 -t upload
```

## Desktop simulator

Needs SDL2.

```sh
pio run -e simulator -t exec
```

Left and right change the level, Enter starts and stops, and holding Enter cycles the timer.

## iOS app

Open `ios/Cooler.xcodeproj` in Xcode (iOS 17 or later). To run on a device, select your own signing team. In the iOS Simulator the app uses a built-in demo cooler instead of Bluetooth.

## License

[MIT](LICENSE). The Barlow fonts in `ios/Cooler/Fonts` are under the [SIL Open Font License](ios/Cooler/Fonts/OFL.txt).

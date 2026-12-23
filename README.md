# NotchStats

Live CPU, GPU, RAM and SSD usage in your Mac's notch. Click it and it opens into a full dashboard.

![NotchStats closed](docs/closed.png)

![NotchStats dashboard](docs/dashboard.png)

## What it shows

- **Closed:** CPU, GPU, RAM and SSD use. A number turns orange at 80% and red at 95%.
- **CPU, GPU and RAM:** charts of the last minute, plus memory pressure and swap.
- **Core heat map:** how hard every processor core has been working.
- **Heat:** CPU, GPU, RAM, SSD and battery temperatures, power draw and fan speed.
- **Network and SSD:** live download, upload, read and write speeds.
- **Top apps:** what is using the most CPU or RAM.

It works on screens without a notch too. There it draws a small one at the top.

## Install

You need a Mac with Apple silicon, macOS 14 or later, and Apple's command line tools (`xcode-select --install`).

```bash
git clone https://github.com/suhaanthayyil/notchstats.git
cd notchstats
./install.sh
```

This builds the app, puts it in `~/Applications` and starts it at every login. To remove it, run `./uninstall.sh`.

## Good to know

- Everything stays on your Mac. The app makes no network requests and asks for no permissions.
- It appears on the screen that has the menu bar.
- Temperatures, fans and power come from sensors Apple does not document, so some may show "–" on other Macs. So far it has only been tested on an M5 Pro with macOS 26.

## Code

| File | What it does |
| --- | --- |
| `Sensors.swift` | Reads the hardware |
| `Model.swift` | Takes a sample every second and keeps the history |
| `Charts.swift` | Draws the charts and the heat map |
| `Views.swift` | Lays out the notch and the dashboard |
| `App.swift` | Handles the window, opening and closing |

## License

[MIT](LICENSE)

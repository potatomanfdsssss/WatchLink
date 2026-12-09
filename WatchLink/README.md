# Watch Link

iPhone app that receives alerts from `watch_kali.py` over Bluetooth LE and shows them as notifications, an on-screen list and (optionally) spoken alerts that play through the car speakers when the phone is on CarPlay.

## 1. Build the .ipa (no Mac needed)

iPhone apps can only be compiled on macOS, so the build runs on GitHub's free Mac machines.

1. Create a GitHub repository and upload everything in this folder, including the hidden `.github` folder.
2. Open the repository's **Actions** tab. The "Build unsigned IPA" workflow runs on every push (or press **Run workflow**).
3. When it finishes, open the run and download **WatchLink-ipa**. Inside the zip is `WatchLink.ipa`.

Public repositories build for free. Private ones use your account's monthly Actions minutes, and Mac minutes count extra.

If the build step fails, copy the error lines from the log so they can be fixed.

## 2. Sideload

Install `WatchLink.ipa` with your sideloading tool. It is unsigned on purpose; the tool signs it with your Apple ID. With a free Apple ID the app has to be re-signed every 7 days.

On first launch, allow **Bluetooth** and **Notifications**.

## 3. Run the scanner with the phone link

On the Kali machine:

```
pip install bless          # add --break-system-packages on Kali if pip refuses
sudo python3 watch_kali.py --phone
```

Use `--phone-adapter hci1` to serve the phone from a specific Bluetooth adapter (for example a second USB dongle, if scanning and the phone link interfere on one adapter).

The app finds the scanner by itself. "Connected" plus a "Last heard" under 10 seconds means alerts will come through.

## What gets sent

- Every alert that beeps on the scanner at Medium or above, plus escalation alerts.
- A heartbeat every 10 seconds with the WiFi and Bluetooth scanner status.

In the app, **Notify from** sets which alerts make a notification and get spoken; everything still appears in the list.

## Limits

- Not on the CarPlay screen: Apple only allows approved app categories there. Spoken alerts play through the car's audio instead.
- Speaking while the app is in the background is set up (background audio), but it needs testing in your car.
- The scanner advertises a Bluetooth service (named `WL-Link`) while `--phone` is on, so other Bluetooth scanners can see that device.

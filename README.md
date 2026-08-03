# Intune Kiosk Script Template Builder

**Made by i3T4AN**

Intune Kiosk Script Template Builder is an interactive PowerShell utility that creates ready-to-deploy Windows kiosk installation and removal scripts for Microsoft Intune. Build a Microsoft Edge website kiosk or a desktop-application kiosk, review the configuration, and generate a matching installer and uninstaller automatically.

The builder is run on a host Windows device. It gathers the configuration there, then saves the generated Intune scripts to a named folder in that user’s **Downloads** directory. The generated scripts—not the builder—are the files uploaded to Intune.

## What it creates

For each kiosk package, the builder creates:

- `Install-<TemplateName>-Kiosk.ps1` — configures Windows Assigned Access, the Windows-managed kiosk sign-in account, and the selected single-app kiosk.
- `Uninstall-<TemplateName>-Kiosk.ps1` — removes Assigned Access and kiosk autologon settings.

Both generated scripts restart the target device after 15 seconds. They are intended to run as **SYSTEM** in 64-bit PowerShell.

Each run also writes a timestamped log to:

```text
C:\ProgramData\KioskTemplateBuilder\Logs\
```

## Supported kiosk types

### Microsoft Edge website kiosk

Creates a full-screen Edge kiosk that opens the website URL you provide. You can set an idle timeout with the left and right arrow keys, or select **No timeout**.

### Desktop application kiosk

Scans machine-wide desktop application EXEs and presents them in an arrow-key picker. It searches the common Start Menu and Program Files locations, while excluding apps stored under individual user profiles such as `C:\Users\...`. The selected EXE path is added to the generated installer, along with any optional application arguments.

> Run the builder on the intended kiosk device whenever possible. The selected application must be installed at the selected path when Intune runs the generated installer.

## Build a kiosk package

1. Copy this folder to a Windows host device.
2. Open PowerShell in this folder and run:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\New-Kiosk-Template.ps1
   ```

3. Use the up and down arrow keys to select the kiosk type, then press **Enter**.

   ![Kiosk type picker](pictures/kiosk-type-picker.png)

4. Enter a **template name**. This becomes the Downloads folder and the generated script file names. Then enter the kiosk display name shown at Windows sign-in.

   ![Edge selection and template name prompt](pictures/edge-template-name.png)

   ![Kiosk display-name prompt](pictures/kiosk-display-name.png)

5. Configure the selected kiosk type.

   - For an Edge kiosk, select **Website** and press **Enter** to enter the URL. Select **Idle timeout** and use left/right arrows to adjust minutes. Press **N** on that row to use no timeout.
   - For a desktop-app kiosk, choose the intended application from the detected-app list and enter optional arguments.

   ![Edge kiosk configuration screen](pictures/edge-settings.png)

6. Review the final summary. Select **Create kiosk package** to write the files, or **Cancel** to exit without creating anything.

7. Open:

   ```text
   Downloads\<TemplateName>\
   ```

   The folder contains the matching installer and uninstaller scripts.

## Deploy with Intune

Upload `Install-<TemplateName>-Kiosk.ps1` as a **Windows PowerShell script** in Intune.

Use these script settings:

| Setting | Value |
| --- | --- |
| Run this script using the logged-on credentials | No |
| Enforce script signature check | No, unless you sign the generated script |
| Run script in 64-bit PowerShell Host | Yes |

Assign the installer only to the intended kiosk device group. The target device must have Microsoft Edge installed for an Edge kiosk, or the chosen desktop application already installed for an app kiosk.

## Remove a kiosk

When it is time to remove a kiosk, upload `Uninstall-<TemplateName>-Kiosk.ps1` through Intune with the same settings above and assign it to the kiosk device.

The uninstaller clears the device’s Assigned Access configuration and kiosk autologon state, then restarts the device. A device supports one Assigned Access configuration, so use the uninstaller only when you intend to remove that kiosk configuration.

## Important behavior

- The installer clears conflicting manual autologon values.
- The installer backs up the existing Windows legal-notice and Ctrl+Alt+Del policy values, then clears the legal notice and allows logon without Ctrl+Alt+Del because either policy can block automatic kiosk sign-in.
- The uninstaller restores those backed-up policy values after removing the kiosk configuration.
- The installer validates that it is running as SYSTEM, in 64-bit PowerShell, with UAC enabled.
- The installer verifies that Assigned Access retained the generated configuration before restarting.
- Test on a non-production kiosk or VM before production deployment.

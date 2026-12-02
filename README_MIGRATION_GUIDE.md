# Antigravity New Laptop Migration Guide

Everything from your previous laptop (all **82+ conversations**, **1.56 GB of Brain artifacts**, **41 custom skills**, **11 plugins**, **4 MCP servers**, **portfolio scratch repos**, **`LOS` project**, and **all git-ignored `.env` secrets**) is packaged inside this folder (`archives\`).

---

## Before Leaving Your Old Laptop

1. **Close Antigravity** completely.
2. Double-click **`1_Finalize_Backup_After_Closing_Antigravity.cmd`** to capture the very last seconds of your current session cleanly (takes ~60–90 seconds).
3. Wait until **OneDrive** shows a **green checkmark** next to `Antigravity_Migration_Backup` (and `Desktop`) so all files are uploaded to the cloud.

---

## On Your New Windows Laptop (3 Steps)

1. **Sign into OneDrive & Install Prerequisites**:
   - Sign into OneDrive so `Antigravity_Migration_Backup` and `Desktop` appear.
   - Right-click the `Antigravity_Migration_Backup` folder in File Explorer and choose **"Always keep on this device"** so OneDrive downloads all 4 `.zip` files locally.
   - Install **Git for Windows**, **Node.js**, and **Google Antigravity**.
2. **Sign into Antigravity Once, Then Close It**:
   - Open Google Antigravity, sign in with the **exact same Google account**, and then **close Antigravity completely**.
3. **Run the One-Click Restore**:
   - Double-click **`2_Run_On_New_Laptop_Restore.cmd`**.
   - It automatically restores `~/.gemini`, all conversations, brain artifacts, skills, plugins, MCP configs, UI preferences, `LOS`, and all `.env` secret files—and **automatically updates file paths** if your Windows username changed from `itsme`!
   - Re-open Antigravity. *(If the conversation sidebar doesn't appear right away on first boot, start one new chat, type `hi`, and restart Antigravity once to trigger the local SQLite indexer.)*

---

## Post-Restore Optional Sign-Ins
- If any plugin (e.g., Scientific Literature API keys) or CLI tool (`firebase login`, `gcloud auth login`, GitHub credential prompt on first `git push`) asks to authenticate on the new hardware, sign in once as normal.

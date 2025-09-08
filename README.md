# resticCloudpanel

[GitHub Repository](https://github.com/smsheese/resticCloudpanel.git)

This project contains shell scripts for backup and cron job management, likely intended for use with restic and CloudPanel environments.

## Files

- `backup.sh`: Script for performing backups. Likely uses restic or similar tools.
- `cron.sh`: Script for managing or scheduling cron jobs related to backups.
- `dependencies.sh`: Script for installing or checking required dependencies.


## Cloning the Repository


Clone this repository using:

```sh
git clone https://github.com/smsheese/resticCloudpanel.git
cd resticCloudpanel
chmod +x *.sh
```

## Usage


1. **Install Dependencies**
   ```sh
   ./dependencies.sh
   ```

2. **Set Up Environment**
   Copy the sample environment file and update all variables as needed:
   ```sh
   cp .env.sample .env
   ```

3. **Set Up Cron Jobs**
   ```sh
   ./cron.sh
   ```

4. **Run Backup**
   ```sh
   ./backup.sh files        # Backup website files only
   ./backup.sh databases    # Backup databases only
   ./backup.sh all          # Backup both files and databases
   ```

> **Note:**
> Make sure to review each script and configure any environment variables or settings as needed for your environment.

## Requirements
- Bash shell (Linux/macOS/WSL)
- restic (if used in backup.sh)
- Proper permissions to execute scripts


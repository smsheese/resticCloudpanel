#!/bin/bash

# =============================================================================
# Setup Cron Jobs for CloudPanel Backup
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_SCRIPT="${SCRIPT_DIR}/backup.sh"

# Make backup script executable
chmod +x "$BACKUP_SCRIPT"


# Load environment variables
if [ -f "$SCRIPT_DIR/.env" ]; then
	set -a
	. "$SCRIPT_DIR/.env"
	set +a
fi

# Set file backup hour from env or default to 2
FILE_BACKUP_HOUR="${FILE_BACKUP_HOUR:-2}"

# Create cron jobs
echo "Setting up cron jobs..."

# Add cron jobs to current user's crontab
(crontab -l 2>/dev/null; echo "# CloudPanel Backup Jobs") | crontab -
(crontab -l 2>/dev/null; echo "# Database backup - every hour") | crontab -
(crontab -l 2>/dev/null; echo "0 * * * * $BACKUP_SCRIPT databases >> ${SCRIPT_DIR}/logs/cron.log 2>&1") | crontab -
(crontab -l 2>/dev/null; echo "# File backup - daily at ${FILE_BACKUP_HOUR} AM") | crontab -
(crontab -l 2>/dev/null; echo "0 ${FILE_BACKUP_HOUR} * * * $BACKUP_SCRIPT files >> ${SCRIPT_DIR}/logs/cron.log 2>&1") | crontab -

echo "Cron jobs added successfully!"
echo ""
echo "Current crontab:"
crontab -l

echo ""
echo "You can manually run backups with:"
echo "  Database backup: $BACKUP_SCRIPT databases"
echo "  File backup: $BACKUP_SCRIPT files"
echo "  Full backup: $BACKUP_SCRIPT all"
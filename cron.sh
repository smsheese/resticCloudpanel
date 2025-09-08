#!/bin/bash

# =============================================================================
# Setup Cron Jobs for CloudPanel Backup
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_SCRIPT="${SCRIPT_DIR}/backup.sh"

# Make backup script executable
chmod +x "$BACKUP_SCRIPT"

# Create cron jobs
echo "Setting up cron jobs..."

# Add cron jobs to current user's crontab
(crontab -l 2>/dev/null; echo "# CloudPanel Backup Jobs") | crontab -
(crontab -l 2>/dev/null; echo "# Database backup - every hour") | crontab -
(crontab -l 2>/dev/null; echo "0 * * * * $BACKUP_SCRIPT databases >> ${SCRIPT_DIR}/logs/cron.log 2>&1") | crontab -
(crontab -l 2>/dev/null; echo "# File backup - daily at 2 AM") | crontab -
(crontab -l 2>/dev/null; echo "0 2 * * * $BACKUP_SCRIPT files >> ${SCRIPT_DIR}/logs/cron.log 2>&1") | crontab -

echo "Cron jobs added successfully!"
echo ""
echo "Current crontab:"
crontab -l

echo ""
echo "You can manually run backups with:"
echo "  Database backup: $BACKUP_SCRIPT databases"
echo "  File backup: $BACKUP_SCRIPT files"
echo "  Full backup: $BACKUP_SCRIPT all"
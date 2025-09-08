#!/bin/bash

# =============================================================================
# Install Dependencies for CloudPanel Backup Script
# =============================================================================

echo "Installing dependencies for CloudPanel backup script..."

# Update package list
apt update

# Install required packages
apt install -y \
    restic \
    p7zip-full \
    sshpass \
    mysql-client

# Verify installations
echo "Verifying installations..."

if command -v restic &> /dev/null; then
    echo "✓ Restic installed: $(restic version)"
else
    echo "✗ Restic installation failed"
fi

if command -v 7z &> /dev/null; then
    echo "✓ 7zip installed: $(7z | head -1)"
else
    echo "✗ 7zip installation failed"
fi

if command -v sshpass &> /dev/null; then
    echo "✓ sshpass installed"
else
    echo "✗ sshpass installation failed"
fi

if command -v mysqldump &> /dev/null; then
    echo "✓ MySQL client installed"
else
    echo "✗ MySQL client installation failed"
fi

echo "Dependencies installation completed!"
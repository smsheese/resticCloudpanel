#!/bin/bash

# =============================================================================
# CloudPanel Backup Script with Restic and Hetzner Storage Box
# =============================================================================

# Load environment variables from .env file
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"

if [[ -f "$ENV_FILE" ]]; then
    # Load .env file, ignoring comments and empty lines
    export $(grep -v '^#' "$ENV_FILE" | grep -v '^$' | xargs)
else
    echo "ERROR: .env file not found at $ENV_FILE"
    echo "Please create a .env file with your configuration."
    exit 1
fi

# Derived Configuration (computed from .env variables)
export RESTIC_REPOSITORY="sftp:${SFTP_USER}@${SFTP_HOST}/backups"
export TMP_DIR="${SCRIPT_DIR}/tmp"
export LOG_DIR="${SCRIPT_DIR}/logs"

# =============================================================================
# SFTP Configuration for Restic
# =============================================================================

# Create SSH config for passwordless SFTP access
setup_ssh_config() {
    local ssh_config_dir="$HOME/.ssh"
    local ssh_config_file="$ssh_config_dir/config"
    
    # Create .ssh directory if it doesn't exist
    mkdir -p "$ssh_config_dir"
    chmod 700 "$ssh_config_dir"
    
    # Check if Hetzner config already exists
    if ! grep -q "Host hetzner-backup" "$ssh_config_file" 2>/dev/null; then
        log "Adding Hetzner Storage Box SSH configuration..."
        cat >> "$ssh_config_file" << EOF

# Hetzner Storage Box Configuration for Backup
Host hetzner-backup
    HostName $SFTP_HOST
    User $SFTP_USER
    Port $SFTP_PORT
    PasswordAuthentication yes
    PubkeyAuthentication no
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
    LogLevel ERROR

EOF
        chmod 600 "$ssh_config_file"
    fi
    
    # Update restic repository to use SSH config
    export RESTIC_REPOSITORY="sftp:hetzner-backup:/backups"
}

# Function to run restic commands with SFTP password
run_restic_with_auth() {
    local cmd="$1"
    shift
    
    # Use sshpass to provide password for SFTP connection
    SSHPASS="$SFTP_PASSWORD" sshpass -e restic "$cmd" "$@"
}

# =============================================================================
# Script Functions
# =============================================================================

# ...existing code...
# Logging function
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${LOG_DIR}/backup.log"
}

# Error handling
error_exit() {
    log "ERROR: $1"
    cleanup
    exit 1
}

# Cleanup function
cleanup() {
    log "Cleaning up temporary files..."
    rm -rf "${TMP_DIR:?}/"*
}

# Create necessary directories
setup_directories() {
    mkdir -p "${TMP_DIR}" "${LOG_DIR}"
    if [[ $? -ne 0 ]]; then
        error_exit "Failed to create necessary directories"
    fi
}

# Check dependencies
check_dependencies() {
    local deps=("restic" "7z" "mysqldump" "sshpass")
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &> /dev/null; then
            error_exit "Required dependency '$dep' is not installed"
        fi
    done
}

# Initialize restic repository if it doesn't exist
init_restic_repo() {
    log "Checking restic repository..."
    if ! run_restic_with_auth snapshots &> /dev/null; then
        log "Initializing restic repository..."
        run_restic_with_auth init || error_exit "Failed to initialize restic repository"
    fi
}

# Get list of CloudPanel users (excluding system users)
get_cloudpanel_users() {
    local users=()
    local skip_array=($SKIP_USERS)
    
    for user_dir in "${BACKUP_BASE_DIR}"/*; do
        if [[ -d "$user_dir" ]]; then
            local username=$(basename "$user_dir")
            local htdocs_dir="${user_dir}/htdocs"
            
            # Check if user should be skipped
            if [[ " ${skip_array[*]} " =~ " ${username} " ]]; then
                continue
            fi
            
            # Check if htdocs directory exists
            if [[ -d "$htdocs_dir" ]]; then
                users+=("$username")
            fi
        fi
    done
    
    echo "${users[@]}"
}

# Get list of MySQL databases
get_databases() {
    local databases=()
    local skip_array=($SKIP_DATABASES)
    
    local all_dbs=$(mysql -h"$MYSQL_HOST" -P"$MYSQL_PORT" -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" -e "SHOW DATABASES;" | tail -n +2)
    
    for db in $all_dbs; do
        if [[ ! " ${skip_array[*]} " =~ " ${db} " ]]; then
            databases+=("$db")
        fi
    done
    
    echo "${databases[@]}"
}

# Backup files function
backup_files() {
    log "Starting file backup..."
    
    local users=($(get_cloudpanel_users))
    local backup_paths=()
    
    if [[ ${#users[@]} -eq 0 ]]; then
        log "No CloudPanel users found for backup"
        return 0
    fi
    
    # Prepare backup paths
    for user in "${users[@]}"; do
        local htdocs_path="${BACKUP_BASE_DIR}/${user}/htdocs"
        if [[ -d "$htdocs_path" ]]; then
            backup_paths+=("$htdocs_path")
            log "Added to backup: $htdocs_path"
        fi
    done
    
    if [[ ${#backup_paths[@]} -eq 0 ]]; then
        log "No valid htdocs directories found for backup"
        return 0
    fi
    
    # Create restic backup
    log "Creating restic backup for files..."
    local backup_name="files-$(date +%Y%m%d-%H%M%S)"
    
    run_restic_with_auth backup "${backup_paths[@]}" \
        --tag "files" \
        --tag "daily" \
        --hostname "$(hostname)" || error_exit "File backup failed"
    
    log "File backup completed successfully"
    
    # Apply retention policy for files
    apply_file_retention
}

# Backup databases function
backup_databases() {
    log "Starting database backup..."
    
    local databases=($(get_databases))
    
    if [[ ${#databases[@]} -eq 0 ]]; then
        log "No databases found for backup"
        return 0
    fi
    
    local db_backup_dir="${TMP_DIR}/db-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$db_backup_dir"
    
    # Dump each database
    for db in "${databases[@]}"; do
        log "Backing up database: $db"
        local dump_file="${db_backup_dir}/${db}.sql"
        
        mysqldump -h"$MYSQL_HOST" -P"$MYSQL_PORT" -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" \
            --single-transaction \
            --routines \
            --triggers \
            --events \
            --add-drop-database \
            --databases "$db" > "$dump_file"
        
        if [[ $? -ne 0 ]]; then
            log "WARNING: Failed to backup database $db"
            continue
        fi
        
        # Compress with 7zip
        log "Compressing database dump: $db"
        7z a -t7z -m0=lzma2 -mx="$COMPRESSION_LEVEL" -mfb=64 -md=32m -ms=on -p"$SEVEN_ZIP_PASSWORD" \
            "${dump_file}.7z" "$dump_file" &> /dev/null
        
        if [[ $? -eq 0 ]]; then
            rm "$dump_file"
        else
            log "WARNING: Failed to compress database dump for $db"
        fi
    done
    
    # Create restic backup of compressed database dumps
    log "Creating restic backup for databases..."
    
    run_restic_with_auth backup "$db_backup_dir" \
        --tag "databases" \
        --tag "hourly" \
        --hostname "$(hostname)" || error_exit "Database backup failed"
    
    log "Database backup completed successfully"
    
    # Cleanup local database dumps
    rm -rf "$db_backup_dir"
    
    # Apply retention policy for databases
    apply_db_retention
}

# Apply file retention policy
apply_file_retention() {
    log "Applying file retention policy..."
    
    # Keep daily backups
    run_restic_with_auth forget --tag "files" --keep-daily "$FILE_RETENTION_DAILY" --prune
    
    # Keep weekly backups
    run_restic_with_auth forget --tag "files" --keep-weekly "$FILE_RETENTION_WEEKLY" --prune
    
    # Keep monthly backups
    run_restic_with_auth forget --tag "files" --keep-monthly "$FILE_RETENTION_MONTHLY" --prune
    
    # Keep yearly backups
    run_restic_with_auth forget --tag "files" --keep-yearly "$FILE_RETENTION_YEARLY" --prune
    
    log "File retention policy applied"
}

# Apply database retention policy
apply_db_retention() {
    log "Applying database retention policy..."
    
    # Keep hourly backups
    run_restic_with_auth forget --tag "databases" --keep-hourly "$DB_RETENTION_HOURLY" --prune
    
    # Keep daily backups
    run_restic_with_auth forget --tag "databases" --keep-daily "$DB_RETENTION_DAILY" --prune
    
    # Keep weekly backups
    run_restic_with_auth forget --tag "databases" --keep-weekly "$DB_RETENTION_WEEKLY" --prune
    
    # Keep monthly backups
    run_restic_with_auth forget --tag "databases" --keep-monthly "$DB_RETENTION_MONTHLY" --prune
    
    # Keep yearly backups
    run_restic_with_auth forget --tag "databases" --keep-yearly "$DB_RETENTION_YEARLY" --prune
    
    log "Database retention policy applied"
}

# Main backup function
main() {
    local backup_type="$1"
    
    log "=== CloudPanel Backup Script Started ==="
    log "Backup type: $backup_type"
    log "Hostname: $(hostname)"
    
    # Setup
    setup_directories
    check_dependencies
    setup_ssh_config
    init_restic_repo
    
    case "$backup_type" in
        "files")
            backup_files
            ;;
        "databases")
            backup_databases
            ;;
        "all")
            backup_files
            backup_databases
            ;;
        *)
            error_exit "Invalid backup type. Use: files, databases, or all"
            ;;
    esac
    
    cleanup
    log "=== CloudPanel Backup Script Completed ==="
}

# =============================================================================
# Script Execution
# =============================================================================

# Check if script is run with arguments
if [[ $# -eq 0 ]]; then
    echo "Usage: $0 {files|databases|all}"
    echo ""
    echo "  files     - Backup website files only"
    echo "  databases - Backup databases only"
    echo "  all       - Backup both files and databases"
    exit 1
fi

# Set up signal handlers for cleanup
trap cleanup EXIT
trap 'error_exit "Script interrupted"' INT TERM

# Run main function
main "$1"
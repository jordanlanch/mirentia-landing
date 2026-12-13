#!/bin/bash
# mirentia-maintenance.sh — mantenimiento semanal del VPS mirentia.
#
# Que hace, en orden:
#   1. Reporta el estado del disco.
#   2. Aplica la retencion de backups offsite del nodo homelab
#      (la misma que dispara el nodo: offsite-retention.sh, KEEP configurable).
#   3. Recorta el journal de systemd a JOURNAL_MAX.
#   4. Limpia la cache de apt.
#   5. Poda imagenes dangling y build cache de Docker.
#   6. Verifica que la retencion de snapshots de /var/backups/docker siga funcionando.
#   7. Chequea que el backup offsite mas reciente sea reciente y no este truncado.
#   8. Reporta el estado final y los mayores consumidores de disco.
#
# NO toca: volumenes de Docker, bases de datos, contenedores en ejecucion,
# ni backups completos que esten dentro de la retencion.
#
# Uso:
#   mirentia-maintenance.sh            # ejecuta las acciones
#   mirentia-maintenance.sh --dry-run  # solo muestra que haria
#
# Log: /var/log/mirentia-maintenance.log

set -uo pipefail

DRY=0
case "${1:-}" in
	--dry-run) DRY=1 ;;
	"") ;;
	*) echo "uso: $0 [--dry-run]" >&2; exit 2 ;;
esac

LOG=/var/log/mirentia-maintenance.log
BACKUP_DIR=/home/homelab-backup/backups/homelab
RETENTION_SH=/home/homelab-backup/bin/offsite-retention.sh
SNAP_DIR=/var/backups/docker
SNAP_RETENTION_DAYS=28
JOURNAL_MAX=500M
FREE_WARN_PCT=20

log() { printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" | tee -a "$LOG"; }

# Ejecuta un comando, o solo lo anuncia en dry-run. La salida va al log.
run() {
	if [ "$DRY" = "1" ]; then
		log "DRY-RUN: $*"
		return 0
	fi
	log "RUN: $*"
	if ! "$@" >>"$LOG" 2>&1; then
		log "ERROR: fallo -> $*"
	fi
}

used_pct() { df --output=pcent / | tail -1 | tr -dc '0-9'; }

log "=== inicio (dry-run=$DRY) ==="
log "disco antes: $(df -h / | tail -1)"

# 1) Retencion de backups offsite
if [ -x "$RETENTION_SH" ]; then
	keep=$(grep -E '^KEEP=' "$RETENTION_SH" | head -1 | cut -d= -f2)
	total=$(find "$BACKUP_DIR" -maxdepth 1 -type f -name 'backup-*.tar.gz.enc' 2>/dev/null | wc -l)
	log "backups offsite: $total archivos, KEEP=$keep"
	if [ -n "$keep" ] && [ "$total" -gt "$keep" ]; then
		if [ "$DRY" = "1" ]; then
			find "$BACKUP_DIR" -maxdepth 1 -type f -name 'backup-*.tar.gz.enc' -printf '%T@ %f\n' \
				| sort -rn | cut -d' ' -f2- | tail -n +"$((keep + 1))" \
				| while read -r f; do log "DRY-RUN: borraria $f"; done
		else
			run "$RETENTION_SH"
		fi
	else
		log "retencion de backups: nada que borrar"
	fi
else
	log "WARN: no existe $RETENTION_SH"
fi

# 2) Journal de systemd
log "journal: $(journalctl --disk-usage 2>/dev/null | tail -1)"
run journalctl --vacuum-size="$JOURNAL_MAX"

# 3) Cache de apt
run apt-get clean

# 4) Docker: solo imagenes dangling y build cache. Nunca volumenes.
run docker image prune -f
run docker builder prune -f

# 5) Snapshots de volumenes en /var/backups/docker
snap_total=$(find "$SNAP_DIR" -maxdepth 1 -type f -name '*.tar.gz' 2>/dev/null | wc -l)
snap_old=$(find "$SNAP_DIR" -maxdepth 1 -type f -name '*.tar.gz' -mtime +"$SNAP_RETENTION_DAYS" 2>/dev/null | wc -l)
log "snapshots docker: $snap_total archivos, $(du -sh "$SNAP_DIR" 2>/dev/null | cut -f1), $snap_old con mas de ${SNAP_RETENTION_DAYS} dias"
if [ "$snap_old" -gt 0 ]; then
	log "WARN: hay $snap_old snapshots vencidos sin borrar; revisar /usr/local/bin/docker-volume-snapshot.sh"
fi

# 6) Salud del backup offsite mas reciente
newest=$(ls -1 "$BACKUP_DIR"/backup-*.tar.gz.enc 2>/dev/null | sort | tail -1)
if [ -n "$newest" ]; then
	name=${newest##*/}
	size=$(stat -c %s "$newest")
	mtime=$(stat -c %Y "$newest")
	stamp=${name#backup-}
	stamp=${stamp%%.tar.gz.enc}
	bdate=$(date -u -d "${stamp:0:4}-${stamp:4:2}-${stamp:6:2} ${stamp:9:2}:${stamp:11:2}:${stamp:13:2}" +%s 2>/dev/null || echo 0)
	age_days=$(( ($(date +%s) - bdate) / 86400 ))
	log "backup mas reciente: $name ($((size / 1048576)) MB, ${age_days} dias)"
	if [ "$mtime" -lt 1000000000 ]; then
		log "WARN: $name tiene mtime en epoch 0: backup truncado, revisar"
	fi
	if [ "$size" -lt 1073741824 ]; then
		log "WARN: $name pesa menos de 1 GB: posible backup truncado"
	fi
	if [ "$age_days" -gt 2 ]; then
		log "WARN: el backup mas reciente tiene ${age_days} dias: el nodo no esta enviando"
	fi
else
	log "WARN: no hay backups offsite en $BACKUP_DIR"
fi

# 7) Estado final
log "disco despues: $(df -h / | tail -1)"
log "mayores consumidores de /:"
timeout 120 du -xhd1 / 2>/dev/null | sort -hr | head -6 | while read -r sz dir; do
	log "  $sz  $dir"
done
pct=$(used_pct)
if [ "$pct" -ge $((100 - FREE_WARN_PCT)) ]; then
	log "WARN: disco al ${pct}% usado (umbral: ${FREE_WARN_PCT}% libre)"
fi
log "=== fin ==="

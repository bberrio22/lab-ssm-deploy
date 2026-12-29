#!/usr/bin/env bash
#
# Ejecuta un documento de Systems Manager en una instancia y espera el resultado.
# Uso: ssm-run.sh DOCUMENTO INSTANCIA [SEGUNDOS_MAXIMOS]
#
# No usa "aws ssm wait command-executed": ese espera como máximo 100 segundos y
# un despliegue tarda más. Sale con 0 solo si el comando terminó en Success.
set -euo pipefail

doc="${1:?Falta el nombre del documento}"
instance="${2:?Falta el ID de la instancia}"
max_seconds="${3:-1800}"

cmd_id="$(aws ssm send-command \
  --document-name "$doc" \
  --instance-ids "$instance" \
  --comment "GitHub Actions ${GITHUB_RUN_ID:-manual}" \
  --timeout-seconds 120 \
  --query 'Command.CommandId' --output text)"
echo "Comando enviado: $cmd_id"

deadline=$(( $(date +%s) + max_seconds ))
status=""
sleep 3
while :; do
  if out="$(aws ssm get-command-invocation \
        --command-id "$cmd_id" --instance-id "$instance" \
        --query 'Status' --output text 2>&1)"; then
    status="$out"
    case "$status" in
      Pending|InProgress|Delayed) ;;
      *) break ;;
    esac
  else
    # Justo después de enviarlo, la consulta puede fallar unos segundos.
    case "$out" in
      *InvocationDoesNotExist*) ;;
      *) echo "$out" >&2; exit 1 ;;
    esac
  fi
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "Se acabó el tiempo de espera (${max_seconds} s). El comando puede seguir ejecutándose en el servidor." >&2
    exit 1
  fi
  sleep 5
done

echo "Estado final: $status"
echo "----- salida -----"
aws ssm get-command-invocation --command-id "$cmd_id" --instance-id "$instance" \
  --query 'StandardOutputContent' --output text || true
err="$(aws ssm get-command-invocation --command-id "$cmd_id" --instance-id "$instance" \
  --query 'StandardErrorContent' --output text || true)"
if [ -n "$err" ] && [ "$err" != "None" ]; then
  echo "----- errores -----"
  echo "$err"
fi

[ "$status" = "Success" ]

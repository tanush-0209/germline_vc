#!/usr/bin/env bash
set -euo pipefail
# Settings arrive either as flags (AWS Batch Ref:: parameters, which Batch can
# only substitute inside the command) or as environment variables, the older
# way. Flags win when both are given.
SAMPLESHEET=""
OUTDIR=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --samplesheet) SAMPLESHEET="$2"; shift 2 ;;
    --outdir)      OUTDIR="$2";      shift 2 ;;
    --ref_name)    REF_NAME="$2";    shift 2 ;;
    --threads)     THREADS="$2";     shift 2 ;;
    --region)      REGION="$2";      shift 2 ;;
    *) echo "[batch_run] unknown argument: $1" >&2; exit 2 ;;
  esac
done

# --samplesheet is the full s3:// path to the samplesheet; the folder holding it
# also holds the FASTQs and the reference, because the samplesheet's paths are
# relative to its own folder.
if [[ -n "$SAMPLESHEET" ]]; then
  DATA="${SAMPLESHEET%/*}"
  SHEET_NAME="${SAMPLESHEET##*/}"
else
  SHEET_NAME="samplesheet.csv"
fi
[[ -n "$OUTDIR" ]] && RESULTS="$OUTDIR"

: "${DATA:?give --samplesheet, or set DATA}"
: "${RESULTS:?give --outdir, or set RESULTS}"
: "${REF_NAME:=smoke.fa}"
: "${THREADS:=2}"
: "${REGION:=smoke_1mb}"

job=${AWS_BATCH_JOB_ID:-local}
work=$(mktemp -d /tmp/run.XXXXXX)

echo "[batch_run] 1/3 copying ${DATA}/ to ${work}/data"
aws s3 cp "${DATA%/}/" "${work}/data/" --recursive --no-progress

echo "[batch_run] 2/3 running the pipeline: SHEET=${SHEET_NAME} REF=${REF_NAME} REGION=${REGION:-unset} THREADS=${THREADS}"
cd "${work}/data"
REF="${work}/data/${REF_NAME}" REGION="${REGION}" THREADS="${THREADS}" \
    bash /pipeline/run_pipeline.sh \
    --samplesheet "${SHEET_NAME}" --outdir "${work}/out"

# With --outdir the caller already names the run's own folder, so nothing is
# appended. The environment-variable path keeps the old job-id suffix.
dest="${RESULTS%/}"
[[ -z "$OUTDIR" ]] && dest="${dest}/${job}"
echo "[batch_run] 3/3 copying ${work}/out/results/ to ${dest}/"
aws s3 cp "${work}/out/results/" "${dest}/" --recursive --no-progress
echo "[batch_run] done"

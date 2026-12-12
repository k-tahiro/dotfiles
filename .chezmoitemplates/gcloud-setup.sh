(
    set -euo pipefail

    gcloud_python_version="3.13"
    gcloud_data_dir={{ joinPath .chezmoi.homeDir ".local" "share" "gcloud" | quote }}
    gcloud_venv_dir="${gcloud_data_dir}/venv"
    gcloud_python_bin="${gcloud_venv_dir}/bin/python"
    gcloud_ca_file="${gcloud_data_dir}/ca-certs.pem"

    mkdir -p "$gcloud_data_dir"

    # gcloud より先に uv を確実に導入し、uv 管理の Python で専用 venv を作成する
    mise install -y uv
    UV_SYSTEM_CERTS=true mise exec uv -- uv python install "$gcloud_python_version"

    if ! "$gcloud_python_bin" --version >/dev/null 2>&1; then
        UV_SYSTEM_CERTS=true mise exec uv -- uv venv --managed-python --clear --python "$gcloud_python_version" "$gcloud_venv_dir"
    fi

    if ! "$gcloud_python_bin" -c 'import certifi' >/dev/null 2>&1; then
        UV_SYSTEM_CERTS=true mise exec uv -- uv pip install --python "$gcloud_python_bin" certifi
    fi

    tmp_os_ca="$(mktemp)"
    tmp_out="$(mktemp)"
    trap 'rm -f "$tmp_os_ca" "$tmp_out"' EXIT

    if [ "$(uname -s)" = "Darwin" ]; then
        security find-certificate -a -p /System/Library/Keychains/SystemRootCertificates.keychain >> "$tmp_os_ca"
        security find-certificate -a -p /Library/Keychains/System.keychain >> "$tmp_os_ca"
        if [ -f "${HOME}/Library/Keychains/login.keychain-db" ]; then
            security find-certificate -a -p "${HOME}/Library/Keychains/login.keychain-db" >> "$tmp_os_ca" 2>/dev/null || true
        fi
    else
        for candidate in \
            /etc/ssl/certs/ca-certificates.crt \
            /etc/pki/tls/certs/ca-bundle.crt \
            /etc/ssl/ca-bundle.pem \
            /etc/ca-certificates/extracted/tls-ca-bundle.pem; do
            if [ -r "$candidate" ]; then
                cat "$candidate" >> "$tmp_os_ca"
                break
            fi
        done
    fi

    "$gcloud_python_bin" - "$tmp_os_ca" "$tmp_out" <<'PYEOF'
import pathlib
import re
import sys
import certifi

os_ca_path = pathlib.Path(sys.argv[1])
out_path = pathlib.Path(sys.argv[2])

sources = [pathlib.Path(certifi.where()).read_text(encoding="utf-8", errors="ignore")]
if os_ca_path.is_file():
    sources.append(os_ca_path.read_text(encoding="utf-8", errors="ignore"))

pem_re = re.compile(
    r"-----BEGIN CERTIFICATE-----\r?\n.*?\r?\n-----END CERTIFICATE-----",
    re.DOTALL,
)
seen = set()
blocks = []
for text in sources:
    for match in pem_re.finditer(text):
        block = match.group(0).replace("\r\n", "\n").strip()
        if block not in seen:
            seen.add(block)
            blocks.append(block)

if not blocks:
    raise SystemExit("Error: no CA certificates were collected.")

out_path.write_text("\n\n".join(blocks) + "\n", encoding="utf-8", newline="\n")
PYEOF

    mv -f "$tmp_out" "$gcloud_ca_file"
)

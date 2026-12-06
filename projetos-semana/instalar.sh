#!/usr/bin/env bash
# Instala a página "Semana do Cantinho" (tarefas da semana) no servidor do Cantinho do Boni.
#
# Uso, como root no terminal do servidor:
#   curl -fsSL https://raw.githubusercontent.com/bonieder/cantinho-system-oficial/projetos-semana/projetos-semana/instalar.sh | bash -s -- PIN
#
# O que faz: acha o banco e a pasta do site, salva um backup do banco em /root,
# cria a tabela projetos_tarefas e coloca projetos.html ao lado do index.html.
# Não altera o index.html nem outras tabelas. Pode rodar de novo sem duplicar nada.

main() {
  set -uo pipefail
  local PIN="${1:-}"
  local BASE="${BASE:-https://raw.githubusercontent.com/bonieder/cantinho-system-oficial/projetos-semana/projetos-semana}"

  ok()    { printf '\033[1;32m%s\033[0m\n' "$*"; }
  aviso() { printf '\033[1;33m%s\033[0m\n' "$*"; }
  passo() { printf '\n\033[1m%s\033[0m\n' "$*"; }
  falha() { printf '\n\033[1;31mPAROU: %s\033[0m\n' "$*"; printf 'Mande um print desta tela para o Claude.\n'; exit 1; }

  echo "== Instalador da Semana do Cantinho =="
  [[ "$PIN" =~ ^[0-9]{4}$ ]] || falha "coloque o PIN de 4 dígitos no fim do comando."
  command -v docker >/dev/null 2>&1 || falha "o docker não está instalado neste servidor."
  docker ps >/dev/null 2>&1 || falha "sem permissão para usar o docker. Entre como root (sudo -i) e rode de novo."
  command -v curl >/dev/null 2>&1 || falha "o curl não está instalado."

  # ---------------------------------------------------------------
  passo "1/6 Procurando o sistema"
  local NOMES PG DBU DBN CADDY RT PGRST WEB=""
  NOMES=$(docker ps --format '{{.Names}}')
  PG=$(echo "$NOMES" | grep -E '^cantinho[-_]postgres$' | head -1)
  [ -n "$PG" ] || PG=$(echo "$NOMES" | grep -i cantinho | grep -i postgres | grep -viE 'backup|rest' | head -1)
  [ -n "$PG" ] || falha "não achei o container do banco (cantinho_postgres)."
  DBU=$(docker exec "$PG" printenv POSTGRES_USER 2>/dev/null); DBU=${DBU:-cantinho}
  DBN=$(docker exec "$PG" printenv POSTGRES_DB 2>/dev/null); DBN=${DBN:-$DBU}
  CADDY=$(echo "$NOMES" | grep -E '^cantinho[-_]caddy$' | head -1)
  RT=$(echo "$NOMES" | grep -E '^cantinho[-_]realtime$' | head -1)
  PGRST=$(echo "$NOMES" | grep -E '^cantinho[-_]postgrest$' | head -1)
  if [ -n "$CADDY" ]; then
    while IFS='|' read -r SRC DST; do
      if [ -n "$SRC" ] && [ -f "$SRC/index.html" ]; then WEB="$SRC"; break; fi
    done < <(docker inspect -f '{{range .Mounts}}{{.Source}}|{{.Destination}}{{"\n"}}{{end}}' "$CADDY")
  fi
  if [ -z "$WEB" ] && [ -f /opt/cantinho/data/pb_public/index.html ]; then WEB=/opt/cantinho/data/pb_public; fi
  echo "Banco: $PG ($DBN)"
  echo "Pasta do site: ${WEB:-não encontrada}"
  echo "Tempo real: ${RT:-não tem (a página atualiza a cada 8 segundos)}"
  [ -n "$WEB" ] || falha "não achei a pasta onde fica o index.html do sistema."

  # ---------------------------------------------------------------
  passo "2/6 Pegando o endereço e a chave que o sistema já usa"
  local IDX="$WEB/index.html" URL KEY="" J P SEC
  URL=$(grep -oE "SUPABASE_URL[[:space:]]*[:=][[:space:]]*['\"]https?://[^'\"]+" "$IDX" 2>/dev/null | grep -oE "https?://[^'\"]+" | grep -v 'SEU-PROJETO' | head -1)
  [ -n "$URL" ] || URL=$(grep -oE "createClient\([[:space:]]*['\"]https?://[^'\"]+" "$IDX" 2>/dev/null | grep -oE "https?://[^'\"]+" | head -1)
  URL=${URL%/}
  for J in $(cat "$WEB"/*.html "$WEB"/*.js 2>/dev/null | grep -oE "eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}" | sort -u); do
    P=$(echo "$J" | cut -d. -f2 | tr '_-' '/+')
    while [ $(( ${#P} % 4 )) -ne 0 ]; do P="$P="; done
    if echo "$P" | base64 -d 2>/dev/null | grep -qE '"role"[[:space:]]*:[[:space:]]*"anon"'; then KEY="$J"; break; fi
  done
  if [ -z "$KEY" ] && [ -n "$PGRST" ] && command -v openssl >/dev/null 2>&1; then
    SEC=$(docker exec "$PGRST" printenv PGRST_JWT_SECRET 2>/dev/null)
    if [ -n "$SEC" ]; then
      b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
      local H PL S
      H=$(printf '{"alg":"HS256","typ":"JWT"}' | b64)
      PL=$(printf '{"role":"anon","iss":"cantinho"}' | b64)
      S=$(printf '%s.%s' "$H" "$PL" | openssl dgst -sha256 -hmac "$SEC" -binary | b64)
      KEY="$H.$PL.$S"
      aviso "Gerei uma chave de acesso (anon) com o segredo do próprio servidor."
    fi
  fi
  [ -n "$KEY" ] || falha "não achei a chave de acesso (anon) do sistema."
  echo "API: ${URL:-o mesmo endereço do site}"
  ok "Chave anon encontrada."

  # ---------------------------------------------------------------
  passo "3/6 Baixando os arquivos"
  local TMP; TMP=$(mktemp -d)
  curl -fsSL "$BASE/projetos.html" -o "$TMP/projetos.html" || falha "não consegui baixar a página."
  curl -fsSL "$BASE/projetos_semana.sql" -o "$TMP/projetos_semana.sql" || falha "não consegui baixar o arquivo do banco."
  grep -q "SUPABASE_KEY: ''" "$TMP/projetos.html" || falha "a página baixada veio diferente do esperado."
  ok "Arquivos baixados."

  # ---------------------------------------------------------------
  passo "4/6 Backup do banco (antes de mexer)"
  local BK="/root/backup-antes-projetos-$(date +%Y%m%d-%H%M%S).sql.gz" ST
  docker exec "$PG" pg_dump -U "$DBU" "$DBN" | gzip > "$BK"; ST=${PIPESTATUS[0]}
  { [ "$ST" = 0 ] && [ -s "$BK" ]; } || falha "o backup não funcionou. Nada foi alterado."
  ok "Backup salvo em $BK"

  # ---------------------------------------------------------------
  passo "5/6 Criando a tabela de tarefas"
  docker exec -i -e PGOPTIONS='-c client_min_messages=warning' "$PG" psql -q -v ON_ERROR_STOP=1 -U "$DBU" -d "$DBN" < "$TMP/projetos_semana.sql" \
    || falha "erro ao criar a tabela. O banco voltou como estava."
  local QT; QT=$(docker exec "$PG" psql -tA -U "$DBU" -d "$DBN" -c "select count(*) from public.projetos_tarefas" 2>/dev/null)
  ok "Tabela pronta, com ${QT:-?} tarefas."

  # ---------------------------------------------------------------
  passo "6/6 Colocando a página no ar"
  local EU EK
  EU=$(printf '%s' "$URL" | sed -e 's/[|&\\]/\\&/g')
  EK=$(printf '%s' "$KEY" | sed -e 's/[|&\\]/\\&/g')
  sed -i -e "s|SUPABASE_URL: '',|SUPABASE_URL: '$EU',|" \
         -e "s|SUPABASE_KEY: '',|SUPABASE_KEY: '$EK',|" \
         -e "s|PIN_GERENCIA: '1234'|PIN_GERENCIA: '$PIN'|" "$TMP/projetos.html"
  grep -q "PIN_GERENCIA: '$PIN'" "$TMP/projetos.html" && grep -q "SUPABASE_KEY: '$KEY'" "$TMP/projetos.html" \
    || falha "não consegui configurar a página."
  if [ -f "$WEB/projetos.html" ]; then cp "$WEB/projetos.html" "/root/projetos.html.antes-$(date +%Y%m%d-%H%M%S)"; fi
  cp "$TMP/projetos.html" "$WEB/projetos.html" && chmod 644 "$WEB/projetos.html" || falha "não consegui copiar a página para $WEB."
  ok "Página copiada para $WEB/projetos.html"

  # Teste rápido da API
  sleep 2
  if [ -n "$URL" ]; then
    local C
    C=$(curl -s -o /dev/null -w '%{http_code}' "$URL/rest/v1/projetos_tarefas?select=id&limit=1" -H "apikey: $KEY" -H "Authorization: Bearer $KEY")
    if [ "$C" = 200 ]; then ok "A API está respondendo."; else aviso "A API respondeu $C. Se a página não carregar as tarefas, mande um print desta tela."; fi
  fi
  rm -rf "$TMP"

  echo
  ok "PRONTO!"
  echo "Abra o mesmo endereço que vocês usam para o sistema, trocando o final por /projetos.html"
  echo "Exemplo: https://SEU-ENDERECO/projetos.html"
}

main "$@"

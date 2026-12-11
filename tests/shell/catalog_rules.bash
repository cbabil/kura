#!/bin/bash
# tests/shell/catalog_rules.bash — what every App Catalog template must
# keep to (ADR-032, ADR-042). template_ok <folder> prints the first rule a
# template breaks and fails; catalog-templates.bats runs it over the
# catalog and over broken copies.
#
# The compose file is read by a YAML parser and checked as data, against
# the list of what a template may say: a rule that reads the text can be
# passed by writing the same thing another way (a quoted key, a list on one
# line, another indent).

CATEGORIES='"media", "photos", "files", "documents", "home", "network", "tools"'
VARS_OK='^(KURA_PORT|KURA_DATA|KURA_TZ|KURA_VERSION|KURA_SECRET_[A-Z][A-Z0-9_]*)$'

# compose_json <compose file>: the file as JSON. Anchors and anything that
# is not plain data are refused by the parser, a second document here.
compose_json() {
    ruby -ryaml -rjson -e 'text = File.read(ARGV[0])
        exit 1 unless YAML.parse_stream(text).children.size == 1
        puts JSON.generate(YAML.safe_load(text))' "$1" 2> /dev/null
}

# The rules on a compose file, as jq: prints the first one broken, or
# nothing. $id is the app, $facts its app.json.
# shellcheck disable=SC2016  # jq's variables, not the shell's
COMPOSE_RULES='
def allowed: ["command", "container_name", "depends_on", "environment", "image", "ports",
              "restart", "security_opt", "shm_size", "volumes"];
def texts: type == "array" and all(.[]; type == "string");
def port: "(/(tcp|udp))?$";

# service($svc; $names): one container, kept to itself
def service($svc; $names):
  if $svc != $id and ($svc | test("^" + $id + "-[a-z0-9]+$") | not) then "service \($svc) is not \($id) or \($id)-<role>"
  elif (keys - allowed | length) > 0 then "\($svc) says \((keys - allowed)[0]), which a template may not"
  elif .container_name != $svc then "\($svc) is not its container'"'"'s name"
  elif (.image | type != "string" or (test("^[a-z0-9./-]+:v?[0-9][a-z0-9.-]*$") | not)) then "not pinned: \($svc) \(.image)"
  elif .restart != "unless-stopped" then "\($svc) does not restart"
  elif .security_opt != ["no-new-privileges:true"] then "\($svc) may gain privileges"
  elif ((.volumes // []) | texts | not) then "mount of \($svc) is not a line of text"
  elif any((.volumes // [])[]; test("^\\$\\{KURA_DATA\\}/[a-z]+:/[A-Za-z0-9/._-]+(:ro)?$") | not) then
    "mount " + ([(.volumes // [])[] | select(test("^\\$\\{KURA_DATA\\}/[a-z]+:/[A-Za-z0-9/._-]+(:ro)?$") | not)][0])
  elif ((.environment // {}) | type != "object" or any(.[]; type != "string" and type != "number")) then "environment of \($svc) is not names and values"
  elif ((.depends_on // []) | (texts | not) or any(.[]; IN($names[]) | not)) then "\($svc) waits for what is not in the file"
  elif ((.command // "") | type != "string" and (texts | not)) then "command of \($svc)"
  elif ((.shm_size // "1mb") | type != "string" or (test("^[0-9]+[kmg]b$") | not)) then "shm_size of \($svc)"
  elif $svc != $id and has("ports") then "\($svc) publishes a port"
  elif $svc != $id and has("volumes") and ($facts | has("dataOwner")) then "\($svc) mounts a folder that would be given to the app'"'"'s user"
  else empty end;

# chosen: how the chosen port is published: to the network, or to the device
# alone by an app that is reached over HTTPS only (ADR-045)
def chosen: (if $facts.httpsOnly == true then "^127\\.0\\.0\\.1:" else "^" end) + "\\$\\{KURA_PORT\\}:";

# ports: the chosen port once, the others in the facts
def ports:
  (.ports // []) as $ports
  | if ($ports | texts | not) then "port of \($id) is not a line of text"
    elif ([$ports[] | select(test(chosen + "[0-9]+" + port))] | length) != 1 then "the chosen port is not published once"
    else first($ports[] | select(test(chosen) | not)
        | if test("^[0-9]+:[0-9]+" + port) | not then "port \(.)"
          elif (split(":")[0] | tonumber | IN($facts.fixedPorts[]) | not) then "port \(split(":")[0]) is not in its facts"
          else empty end) end;

def rules:
  if type != "object" or keys != ["services"] or (.services | type != "object") then "more than services at the top"
  else .services as $all | ($all | keys_unsorted) as $names
    | if $names[0] != $id then "its first service is not \($id)"
      elif any($all[]; type != "object") then "a service that is not names and values"
      else first(($names[] as $svc | $all[$svc] | service($svc; $names)), ($all[$id] | ports),
        ($all[$id].image | split(":")[1] | select(. != $facts.version and . != "v" + $facts.version) | "the version shown is not the image'"'"'s"))
      end
  end;
first(rules, "")
'

bad() { echo "$1: $2"; return 1; }

# facts_ok <folder>: app.json says what the interface and kura-apps read
facts_ok() {
    local dir="${1%/}" id
    id="$(basename "${dir}")"
    [[ "${id}" =~ ^[a-z][a-z0-9-]{1,30}$ ]] || bad "${id}" "not an app's name" || return 1
    jq -e --arg id "${id}" "(.id == \$id) and (.name | length > 0) and (.version | test(\"^[0-9][0-9.]*\$\"))
        and (.port >= 1024) and (.port <= 65535) and (.port < 30443 or .port > 30542)
        and (.fixedPorts | type == \"array\" and all(type == \"number\" and (. < 30443 or . > 30542)))
        and (.shared | type == \"array\")
        and (.homepage | startswith(\"https://\")) and (.category | IN(${CATEGORIES}))
        and (.memoryMb | type == \"number\" and . >= 64 and . == floor)
        and ((.dataOwner // 1000) | type == \"number\" and . >= 1 and . <= 65535 and . == floor)
        and ((.https // false) | type == \"boolean\")
        and ((.httpsOnly // false) | type == \"boolean\") and (.httpsOnly != true or .https == true)
        and ((.secrets // []) | type == \"array\" and all(test(\"^[A-Z][A-Z0-9_]{0,30}\$\")))
        and (. as \$f | .signIn as \$s | \$s == null or ((\$s | type == \"object\" and keys == [\"secret\", \"user\"])
            and (\$s.user | type == \"string\" and test(\"^[A-Za-z0-9._@-]{1,64}\$\"))
            and (\$s.secret | IN((\$f.secrets // [])[]))))" \
        "${dir}/app.json" > /dev/null || bad "${id}" "bad facts" || return 1
}

# variables_ok <compose file> <id>: only Kura's values, and the secrets the facts name
variables_ok() {
    local file="$1" id="$2" name used named
    while IFS= read -r name; do
        [[ "${name}" =~ ${VARS_OK} ]] || bad "${id}" "variable ${name}" || return 1
    done < <(grep -o '\${[^}]*}' "${file}" | tr -d '${}' | sort -u)
    ! grep -q '\$[^{]' "${file}" || bad "${id}" "a variable without braces" || return 1
    used="$(grep -o '\${KURA_SECRET_[^}]*}' "${file}" | sed 's/^\${KURA_SECRET_//; s/}$//' | sort -u)"
    named="$(jq -r '(.secrets // [])[]' "$(dirname "${file}")/app.json" | sort -u)"
    [ "${used}" = "${named}" ] || bad "${id}" "its secrets are not the ones its facts name" || return 1
}

# template_ok <folder>: every rule; prints the first one broken
template_ok() {
    local dir="${1%/}" id file compose broken
    id="$(basename "${dir}")"
    file="${dir}/compose.yaml"
    facts_ok "${dir}" || return 1
    [ -f "${file}" ] || bad "${id}" "no compose file" || return 1
    compose="$(compose_json "${file}")" || bad "${id}" "its compose file is not plain YAML" || return 1
    broken="$(jq -r --arg id "${id}" --slurpfile all "${dir}/app.json" '$all[0] as $facts | '"${COMPOSE_RULES}" <<< "${compose}")" ||
        bad "${id}" "its compose file could not be checked" || return 1
    [ -z "${broken}" ] || bad "${id}" "${broken}" || return 1
    variables_ok "${file}" "${id}" || return 1
}

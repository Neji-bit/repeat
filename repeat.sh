#!/bin/bash

# 「コマンド繰り返し実行」をするコマンド。
# 
# 用途：
#   source repeat.sh を実行すると、リピートしたいコマンドの一覧が、番号付きで表示される。
#     $ source repeat.sh
#     $ 1 : echo "hello"
#     $ 2 : ls
#     $ 3 : history
#     $ Choice: 
#
#   Choice で、実行したい番号（複数指定可）を入力すると、そのコマンドが ** 現在のシェル上で ** 実行される。
#
#   また、最初から番号を指定する実行も可能。この場合、リストは表示されない。
#     $ source repeat.sh 2 3
#     $ The following command(s) will be executed:
#     $   ls
#     $   history
#     $ Proceed? [Y/n]:
#   ※ source repeat.sh -y 2 3 と yオプションを付与した場合、Proceed? 確認は省略される。
#
# 設定：
#   コマンド一覧は、以下の３つで指定が可能。（設定が強い順）
#     1: 標準入力。
#     2: -f オプションでコマンド一覧ファイルのパスを指定。
#     3: カレントディレクトリの .repeat ファイル。
#
# コマンド一覧の書き方：
#   １行＝１コマンド、で読み込まれる。
#   "#" によるコメントアウト表記が可能。（エスケープされた"#"は、通常文字として扱われる）
#   空行、行の前後の不要な空白は、トリムされる。   
#

usage() {
  cat <<'EOF'
Usage: source repeat.sh [-y] [-f FILE] [NUMBER ...]
EOF
}

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

strip_line_comment() {
  printf '%s\n' "$1" | sed -E 's/(^|[^\\])#.*/\1/'
}

load_commands_from_stream() {
  local line=""
  local parsed=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    parsed="$(strip_line_comment "$line")"
    parsed="$(trim "$parsed")"
    [[ -z "$parsed" ]] && continue
    COMMANDS+=("$parsed")
  done
}

append_to_shell_history() {
  local is_zsh="$1"
  local cmd="$2"

  if (( is_zsh == 1 )); then
    print -s -- "$cmd" 2>/dev/null || true
    if [[ -n "${HISTFILE:-}" ]]; then
      fc -W "$HISTFILE" 2>/dev/null || true
    fi
  else
    history -s -- "$cmd" 2>/dev/null || true
    history -a 2>/dev/null || true
  fi
}

repeat_main() {
  local IS_ZSH=0
  local YES_MODE=0
  local COMMAND_FILE=""
  local answer=""
  local n=""
  local i=0
  local idx=0
  local cmd_index=0
  local token=""
  local normalized_answer=""
  local OPTIND=1
  declare -a COMMANDS=()
  declare -a SELECTED_NUMBERS=()
  declare -a SELECTED_COMMANDS=()
  declare -a FILTERED_NUMBERS=()
  if [[ -n "${ZSH_VERSION:-}" ]]; then
    IS_ZSH=1
  fi

  while getopts ":yf:h" opt; do
    case "$opt" in
      y) YES_MODE=1 ;;
      f) COMMAND_FILE="$OPTARG" ;;
      h)
        usage
        return 0
        ;;
      :)
        echo "Error: option -$OPTARG requires an argument." >&2
        usage >&2
        return 1
        ;;
      \?)
        echo "Error: invalid option -$OPTARG" >&2
        usage >&2
        return 1
        ;;
    esac
  done
  shift $((OPTIND - 1))

  # Priority:
  # 1) stdin
  # 2) -f file
  # 3) .repeat in current directory
  if [[ -n "$COMMAND_FILE" ]]; then
    if [[ ! -f "$COMMAND_FILE" ]]; then
      echo "Error: command file not found: $COMMAND_FILE" >&2
      return 1
    fi
    load_commands_from_stream <"$COMMAND_FILE"
  elif [[ ! -t 0 ]]; then
    load_commands_from_stream
  elif [[ -f ".repeat" ]]; then
    load_commands_from_stream <".repeat"
  else
    echo "Error: no command list source found." >&2
    echo "Provide stdin, -f FILE, or create .repeat in current directory." >&2
    return 1
  fi

  if [[ ${#COMMANDS[@]} -eq 0 ]]; then
    echo "Error: no commands available." >&2
    return 1
  fi

  if [[ $# -gt 0 ]]; then
    SELECTED_NUMBERS=("$@")
  else
    for ((idx = 1; idx <= ${#COMMANDS[@]}; idx++)); do
      if (( IS_ZSH == 1 )); then
        printf '%d : %s\n' "$idx" "${COMMANDS[idx]}"
      else
        printf '%d : %s\n' "$idx" "${COMMANDS[idx - 1]}"
      fi
    done
    printf 'Choice: '
    if [[ -r /dev/tty ]]; then
      if (( IS_ZSH == 1 )); then
        IFS=' ' read -r -A SELECTED_NUMBERS </dev/tty 2>/dev/null || IFS=' ' read -r -A SELECTED_NUMBERS
      else
        IFS=' ' read -r -a SELECTED_NUMBERS </dev/tty 2>/dev/null || IFS=' ' read -r -a SELECTED_NUMBERS
      fi
    else
      if (( IS_ZSH == 1 )); then
        IFS=' ' read -r -A SELECTED_NUMBERS
      else
        IFS=' ' read -r -a SELECTED_NUMBERS
      fi
    fi
  fi

  FILTERED_NUMBERS=()
  for token in "${SELECTED_NUMBERS[@]}"; do
    token="$(trim "$token")"
    [[ -z "$token" ]] && continue
    FILTERED_NUMBERS+=("$token")
  done
  SELECTED_NUMBERS=("${FILTERED_NUMBERS[@]}")

  if [[ ${#SELECTED_NUMBERS[@]} -eq 0 ]]; then
    return 0
  fi

  for n in "${SELECTED_NUMBERS[@]}"; do
    if [[ ! "$n" =~ ^[0-9]+$ ]]; then
      echo "Error: invalid selection: $n" >&2
      return 1
    fi
    if (( n < 1 || n > ${#COMMANDS[@]} )); then
      echo "Error: selection out of range: $n" >&2
      return 1
    fi
    if (( IS_ZSH == 1 )); then
      cmd_index="$n"
    else
      cmd_index="$((n - 1))"
    fi
    SELECTED_COMMANDS+=("${COMMANDS[cmd_index]}")
  done

  echo "The following command(s) will be executed:"
  for cmd in "${SELECTED_COMMANDS[@]}"; do
    printf '  %s\n' "$cmd"
  done

  if (( YES_MODE == 0 )); then
    printf 'Proceed? [y/N]: '
    if [[ -r /dev/tty ]]; then
      read -r answer </dev/tty 2>/dev/null || read -r answer
    else
      read -r answer
    fi
    answer="${answer:-N}"
    normalized_answer="${answer//[[:space:]]/}"
    if [[ "$normalized_answer" =~ ^[Yy]$ ]]; then
      :
    else
      echo "Canceled."
      return 0
    fi
  fi

  for cmd in "${SELECTED_COMMANDS[@]}"; do
    append_to_shell_history "$IS_ZSH" "$cmd"
    eval "$cmd"
  done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "Error: run this script with 'source' so command effects apply to the current shell." >&2
  echo "Example: source $0 1" >&2
  exit 1
fi

repeat_main "$@"


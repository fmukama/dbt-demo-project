#!/usr/bin/env sh
# Loads .env into the current shell session (macOS / Linux / Git Bash).
#
# Usage:  . ./load-env.sh          (the leading dot matters -- it must be sourced)
#
# Running it as ./load-env.sh instead sets the variables inside a child process
# that exits immediately, leaving your shell unchanged and dbt unable to see them.
#
# Windows PowerShell equivalent: . .\load-env.ps1

_dotenv_file="${1:-.env}"

if [ ! -f "$_dotenv_file" ]; then
    echo "No .env found at $_dotenv_file" >&2
else
    while IFS= read -r _line || [ -n "$_line" ]; do
        # Skip blank lines and comments
        case "$_line" in
            '' | \#*) continue ;;
        esac

        # Skip lines with no '=' at all
        case "$_line" in
            *=*) ;;
            *) continue ;;
        esac

        _key=$(printf '%s' "${_line%%=*}" | tr -d '[:space:]')
        _val="${_line#*=}"

        # Trim surrounding whitespace, then surrounding quotes
        _val="${_val#"${_val%%[![:space:]]*}"}"
        _val="${_val%"${_val##*[![:space:]]}"}"
        case "$_val" in
            \"*\") _val="${_val#\"}" ; _val="${_val%\"}" ;;
            \'*\') _val="${_val#\'}" ; _val="${_val%\'}" ;;
        esac

        export "$_key=$_val"
        echo "  loaded $_key"
    done < "$_dotenv_file"

    echo "Environment loaded from $_dotenv_file"
fi

unset _dotenv_file _line _key _val

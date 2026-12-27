set -g fish_transient_prompt 1
set -g __jeebis_slow_command_ms 3000
set -g __jeebis_face '( ´･ω･`)つ_/'
set -g __jeebis_color green
set -g __jeebis_had_command 0
set -g __jeebis_prompt_ready 0

# One foreground operation per prompt. Never forward command arguments, paths,
# or command output to Tide. A pipeline's final status may belong to another tool.
set -g __jeebis_nix_pattern '(?x)
    ^ (?! .* [;&|\n] ) \s*
    (?: (?: command | time | sudo (?: \s+ -[EHn]+ )? ) \s+ )*
    (?: \S+ / )?
    (
        nix (?: \s+ --(?:offline|refresh|impure|no-warn-dirty|no-write-lock-file) )*
            \s+ (?: build | flake \s+ check )
      | nix-build
      | nixos-rebuild \s+ (?: switch | build | test | boot | dry-build | dry-activate )
      | home-manager \s+ (?: build | switch )
      | just \s+ (?: build | switch | sync | update-apps )
    ) (?: \s | $ )'
set -g __jeebis_nix_sequence 0

function __jeebis_nix_activity
    command timeout 1s "$HOME/.local/bin/tide-activity" $argv --id "$__jeebis_nix_id" --app Nix </dev/null >/dev/null 2>&1
end

function __jeebis_nix_start --argument-names line
    set -l operation (string match --regex --groups-only -- "$__jeebis_nix_pattern" "$line"); or return
    test -S "$XDG_RUNTIME_DIR/tide-island/activity.sock"; and test -x "$HOME/.local/bin/tide-activity"; or return
    if string match --quiet --regex -- '^just\s' "$operation"
        # just searches upward. Other projects may use `just build` without Nix.
        set -l root "$PWD"
        while not test -e "$root/justfile"; and not test -e "$root/Justfile"
            test "$root" != /; or return
            set root (path dirname -- "$root")
        end
        test -f "$root/flake.nix"; or return
    end
    switch "$operation"
        case '*check' '*test' '*dry-activate'
            set -g __jeebis_nix_label 検証
        case '*switch' '*sync' '*update-apps' '*boot'
            set -g __jeebis_nix_label 設定の適用
        case '*'
            set -g __jeebis_nix_label ビルド
    end
    set -g __jeebis_nix_sequence (math $__jeebis_nix_sequence + 1)
    set -g __jeebis_nix_id "nix-$fish_pid-$__jeebis_nix_sequence"
    if not __jeebis_nix_activity working --title "$__jeebis_nix_label"中
        set -e __jeebis_nix_id
        return
    end
    # The done plugin may run before or after our postexec handler. Keep its
    # exclusion until the next prompt, and leave its fallback intact offline.
    if set -q __done_exclude; and not contains -- "$__jeebis_nix_pattern" $__done_exclude
        set -ga __done_exclude "$__jeebis_nix_pattern"
        set -g __jeebis_nix_exclusion (count $__done_exclude)
    end
end

function __jeebis_nix_cleanup --on-event fish_exit
    set -q __jeebis_nix_id; and __jeebis_nix_activity remove
end

function __jeebis_prompt_reset
    set -g __jeebis_prompt_ready 0
    set -e __jeebis_previous_prompt_pwd
    set -e __jeebis_previous_prompt_git
end

function __jeebis_prompt_resize --on-signal WINCH
    __jeebis_prompt_reset
end

function clear --wraps clear
    __jeebis_prompt_reset
    command clear $argv
end

function reset --wraps reset
    __jeebis_prompt_reset
    command reset $argv
end

function __jeebis_prompt_path --argument-names current previous
    if test -n "$previous"
        if test "$current" = "$previous"
            printf '.'
            return
        else if test (path dirname -- "$current") = "$previous"; or test (path dirname -- "$current") = (path dirname -- "$previous")
            printf '.../%s' (path basename -- "$current")
            return
        end
    end
    string replace --regex '^'(string escape --style=regex -- "$HOME")'($|/)' '~$1' -- "$current"
end

# Report activated environments only, without starting language/tool processes.
function __jeebis_prompt_environment_names
    if test -n "$IN_NIX_SHELL"
        set -l label nix
        if test -n "$name"; and not contains -- "$name" shell nix-shell
            set label "nix:$name"
        end
        string replace --all --regex '[[:cntrl:]]' '' -- "$label"
    end
    if test -n "$VIRTUAL_ENV"
        set -l label (string trim -- "$VIRTUAL_ENV_PROMPT")
        set label (string replace --regex '^\((.*)\)$' '$1' -- "$label")
        if test -z "$label"; or contains -- "$label" .venv venv env .env
            set label (path basename -- "$VIRTUAL_ENV")
            if contains -- "$label" .venv venv env .env
                set label (path basename -- (path dirname -- "$VIRTUAL_ENV"))
            end
        end
        string replace --all --regex '[[:cntrl:]]' '' -- "venv:$label"
    end
    if test -n "$CONDA_PREFIX"; and test "$CONDA_SHLVL" != 0
        set -l label "$CONDA_DEFAULT_ENV"
        test -n "$label"; or set label (path basename -- "$CONDA_PREFIX")
        string match --quiet '*/*' -- "$label"; and set label (path basename -- "$label")
        string replace --all --regex '[[:cntrl:]]' '' -- "conda:$label"
    end
end

function __jeebis_prompt_refresh --on-event fish_prompt
    if set -q __jeebis_nix_exclusion
        if test "$__done_exclude[$__jeebis_nix_exclusion]" = "$__jeebis_nix_pattern"
            set -e __done_exclude[$__jeebis_nix_exclusion]
        end
        set -e __jeebis_nix_exclusion
    end
    set -g __jeebis_prompt_time (date +%H:%M:%S)
    set -g __jeebis_prompt_pwd "$PWD"
    set -g __jeebis_prompt_path_label (__jeebis_prompt_path "$PWD" "$__jeebis_previous_prompt_pwd")
    set -g __jeebis_prompt_branch (command git symbolic-ref --quiet --short HEAD 2>/dev/null)
    if test -z "$__jeebis_prompt_branch"
        set -g __jeebis_prompt_branch (command git rev-parse --short HEAD 2>/dev/null)
    end
    set -g __jeebis_prompt_dirty 0
    set -g __jeebis_prompt_git ''
    if test -n "$__jeebis_prompt_branch"
        set -l root (command git rev-parse --show-toplevel 2>/dev/null)
        test -n "$(command git status --porcelain 2>/dev/null)"; and set -g __jeebis_prompt_dirty 1
        set -g __jeebis_prompt_git "$root::$__jeebis_prompt_branch::$__jeebis_prompt_dirty"
    end
    set -g __jeebis_prompt_ready 1
end

function __jeebis_preexec --on-event fish_preexec
    set -g __jeebis_had_command 1
    set -g __jeebis_last_command $argv[1]
    __jeebis_nix_start "$argv[1]"
    if set -q JEEBIS_OUTPUT_TOKEN
        printf '\e]777;jeebis;%s;start\a' $JEEBIS_OUTPUT_TOKEN
    end
end

function __jeebis_command_result --argument-names result duration
    set -l left ''
    set -l right ''
    if test "$result" -ne 0
        set left (set_color red)'✗ '"$result"(set_color normal)
    end
    if test "$duration" -ge $__jeebis_slow_command_ms
        set -l elapsed (printf '%.1fs' (math "$duration / 1000"))
        set right "  $elapsed"
    end
    if test -z "$left"; and test -z "$right"
        return
    end
    if test -n "$right"
        set -l columns 80
        set -q COLUMNS; and set columns $COLUMNS
        set -l padding (math "max(1, $columns - 1 - $(string length --visible -- "$left") - $(string length --visible -- "$right"))")
        printf '%s%*s%s\n' "$left" "$padding" '' "$right"
    else
        printf '%s\n' "$left"
    end
end

function __jeebis_postexec --on-event fish_postexec
    set -l result $status
    set -l duration 0
    set -q CMD_DURATION; and set duration $CMD_DURATION
    set -l command_name (string split -m 1 ' ' -- (string trim -- $argv[1]))[1]
    set -g __jeebis_face '( ´･ω･`)つ_/'
    set -g __jeebis_color green
    if test $result -ne 0
        set -g __jeebis_face '( *｀ω´)/ﾑｷｰ'
        set -g __jeebis_color red
    else if test "$duration" -ge $__jeebis_slow_command_ms
        set -g __jeebis_face '(´っω-)….｡oO'
        set -g __jeebis_color magenta
    else if test "$command_name" = sudo
        set -g __jeebis_face '(-■д■-)ゞｸｲｯ'
        set -g __jeebis_color yellow
    else if string match -rq '^(l|eza)' -- "$command_name"
        set -g __jeebis_face ']ก`-ωｰ́ )ジｰｯ'
        set -g __jeebis_color blue
    else if contains -- "$command_name" cd bd zd sd z zi cdi md / '~' - .. ... ....
        set -g __jeebis_face '≡( ⊂ ˆωˆ )⊃ '
        set -g __jeebis_color cyan
    end
    if set -q JEEBIS_OUTPUT_TOKEN
        printf '\e]777;jeebis;%s;end\a' $JEEBIS_OUTPUT_TOKEN
    end
    if set -q __jeebis_nix_id
        if test $result -eq 0
            __jeebis_nix_activity done --title "$__jeebis_nix_label"完了
        else
            __jeebis_nix_activity done --title "$__jeebis_nix_label"失敗 --failed
        end
        set -e __jeebis_nix_id
    end
    __jeebis_command_result "$result" "$duration"
    if string match --quiet --regex '(^|[;&|]\s*)(command\s+)?(clear|reset)(\s|$)' -- "$argv[1]"
        __jeebis_prompt_reset
    end
    set -g __jeebis_prompt_ready 0
end

function __jeebis_prompt_header
    printf '  %s' "$__jeebis_prompt_time"
    if contains -- --final-rendering $argv
        printf ' %s' "$__jeebis_prompt_path_label"
    else
        # Keep the active location explicit; only completed prompts use deltas.
        set_color brblue
        printf ' %s' (__jeebis_prompt_path "$__jeebis_prompt_pwd" '')
    end
    if test -n "$__jeebis_prompt_branch"
        if contains -- --final-rendering $argv; and test "$__jeebis_prompt_git" = "$__jeebis_previous_prompt_git"
            set_color green
            printf ' '
            if test $__jeebis_prompt_dirty -eq 1
                set_color yellow
                printf '*'
            end
        else
            __jeebis_git_label "$__jeebis_prompt_branch" "$__jeebis_prompt_dirty"
        end
    end
    set_color normal
end

function __jeebis_prompt_environment_labels
    set -l separator ''
    for environment in (__jeebis_prompt_environment_names)
        set -l icon
        switch "$environment"
            case nix 'nix:*'
                set icon ''
                set_color blue
            case 'venv:*'
                set icon ''
                set_color yellow
            case 'conda:*'
                set icon ''
                set_color green
        end
        if contains -- --compact $argv
            printf '%s[%s]' "$separator" "$icon"
        else
            printf '%s[%s %s]' "$separator" "$icon" "$environment"
        end
        set separator ' '
    end
    test -n "$separator"; and set_color normal
end

function fish_prompt
    if test "$__jeebis_prompt_ready" != 1; or test "$__jeebis_prompt_pwd" != "$PWD"
        __jeebis_prompt_refresh
    end
    set -l header (__jeebis_prompt_header $argv | string collect)
    printf '%s' "$header"
    if not contains -- --final-rendering $argv
        set -l environments (__jeebis_prompt_environment_labels | string collect)
        if test -n "$environments"
            set -l columns 80
            set -q COLUMNS; and set columns $COLUMNS
            # Leave the final column unused to avoid terminal auto-wrap.
            set -l padding (math "$columns - 1 - $(string length --visible -- "$header") - $(string length --visible -- "$environments")")
            if test $padding -ge 1
                printf '%*s%s' $padding '' "$environments"
            end
        end
    end
    set_color normal
    if contains -- --final-rendering $argv
        printf ' '
        # Commit context only when this prompt is actually retained in scrollback.
        set -g __jeebis_previous_prompt_pwd "$__jeebis_prompt_pwd"
        set -g __jeebis_previous_prompt_git "$__jeebis_prompt_git"
    else
        printf '\n'
        set_color $__jeebis_color
        printf '%s ' "$__jeebis_face"
        set_color --bold brblue
    end
    printf '❯ '
    set_color normal
end

function fish_right_prompt
    # On the compact command row, fish reserves space for the typed command.
    if contains -- --final-rendering $argv
        __jeebis_prompt_environment_labels --compact
    end
end

function __jeebis_list_on_cd --on-variable PWD
    status is-interactive; and command eza --icons=always
end

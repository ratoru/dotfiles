# Show jj info at the end of pure's first prompt line:
#   <change id> [(conflict)] [(empty)] [closest bookmark]
# Pure's own git info is turned off inside jj repos, where it is just noise.
#
# `jj` only runs when the repo has a new operation or you switch workspace. It
# never snapshots the working copy, so "(empty)" can lag until your next jj command.

typeset -g _jj_prompt_info= _jj_prompt_key=

_jj_prompt_update() {
    emulate -L zsh

    local root=$PWD
    while [[ ! -d $root/.jj && $root != / ]]; do
        root=${root:h}
    done
    if [[ ! -d $root/.jj ]]; then
        _jj_prompt_info= _jj_prompt_key=
        zstyle -d ':prompt:pure:git' show
        return
    fi
    zstyle ':prompt:pure:git' show no

    # In secondary workspaces, .jj/repo is a file holding the path to the real repo.
    local repo=$root/.jj/repo
    if [[ -f $repo ]]; then
        repo=$(<$repo)
        [[ $repo == /* ]] || repo=$root/.jj/$repo
    fi

    # The file names in here are the IDs of the current operation(s).
    local -a heads=($repo/op_heads/heads/*(N:t))
    local key="$root:$heads"
    [[ -n $heads && $key == $_jj_prompt_key ]] && return

    _jj_prompt_key=$key
    _jj_prompt_info=$(jj log --repository $root --ignore-working-copy \
        --no-graph --no-pager --color=never \
        --revisions '@ | heads(::@ & bookmarks())' \
        --template '
            if(current_working_copy,
                change_id.shortest(8)
                ++ if(conflict, " (conflict)")
                ++ if(empty, " (empty)"))
            ++ if(local_bookmarks, " " ++ local_bookmarks.map(|b| b.name()).join(" "))
        ' 2>/dev/null)
}

# Called by pure on every render, so it only reads the cached value.
prompt_pure_precustom() {
    psvar[23]=$_jj_prompt_info
}

# Must run before pure's own precmd, which renders the prompt.
precmd_functions=(_jj_prompt_update ${precmd_functions:#_jj_prompt_update})

# tests/sh/test_helper/python-stand-in.bash — a python3 that lets a test's sitecustomize.py in.

# The installers run python3 -I, which skips PYTHONPATH; this python3, first on PATH, drops the -I.
put_python_stand_in_on_path() {
  local bin="${SANDBOX}/python-stand-in" real_python
  mkdir -p "${bin}" || return 1
  # Without a python3 on PATH to hand the calls to, there is no stand-in to write.
  real_python="$(command -v python3)" || return 1
  # A second call would find the stand-in itself and run it forever.
  [[ "${real_python}" != "${bin}/python3" ]] || return 1
  # The single quotes are the point: the stand-in is a script, written literally.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\nif [[ "$1" == -I ]]; then shift; fi\nexec %q "$@"\n' \
    "${real_python}" > "${bin}/python3" || return 1
  chmod +x "${bin}/python3" || return 1
  export PATH="${bin}:${PATH}"
}

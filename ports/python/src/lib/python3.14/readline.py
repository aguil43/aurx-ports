"""readline para Android, que no trae la biblioteca: la edición, el historial y el tabulador del intérprete nuevo.

La usan pdb, code.interact() e input(). Solo actúa en un terminal.
"""
import sys

# _pyrepl importa rlcompleter, y este a readline, que está a medias: que haga como si no existiera.
_self = sys.modules[__name__]
sys.modules[__name__] = None
try:
    from _pyrepl import readline as _readline
finally:
    sys.modules[__name__] = _self
from _pyrepl.readline import *  # noqa: E402,F403

backend = "readline"


def read_init_file(filename=None):
    pass


def redisplay():
    pass


def set_pre_input_hook(function=None):
    pass


def set_completion_display_matches_hook(function=None):
    pass


def get_completion_type():
    return 0


if _readline.raw_input is None:  # si no lo ha preparado ya el intérprete
    _readline._setup(sys.modules["__main__"].__dict__)
    set_completer(None)  # noqa: F405

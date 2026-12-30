#!/usr/bin/env python3
# platform: host-agnostic
"""Compare Shipyard's installed split compiler with the committed Linux archive."""
from pathlib import Path
import os
import runpy
import sys
import tarfile


def check_link(root, rel, member):
    triple = 'x86_64-unknown-linux-gnu'
    owner = 'llvm22'
    base = triple
    if rel.parent.as_posix() == 'bin':
        name = 'llvm-' + rel.name if rel.name in ('lipo', 'strip') else rel.name
        target = 'bin/' + name
    elif str(rel) in ('include/llvm', 'include/llvm-c', 'lib/libLTO.so', 'lib/libLLVM.so.22.1'):
        target = str(rel)
    elif str(rel) in ('lib/libc++.so.1', 'lib/libc++abi.so.1'):
        owner = 'libcxx22'
        base = 'lib/' + triple
        target = rel.name
    else:
        raise ValueError(f'unexpected sibling link: {rel}')
    expected = f'../../{owner}/{base}/{target}'
    path = root / rel
    boundary = root.parent / owner / base
    if (member.linkname != expected or path.parent.is_symlink()
            or os.readlink(path) != expected or boundary.resolve(strict=True) != boundary
            or not path.resolve(strict=True).is_relative_to(boundary)):
        raise ValueError(f'invalid sibling link: {rel}')


def main(helper, archive, prefix):
    product = runpy.run_path(helper)
    root = Path(prefix)
    if root.is_symlink() or root.name != 'clang22':
        raise ValueError('expected a real clang22 directory')
    root = root.resolve(strict=True)
    with tarfile.open(archive, 'r:gz') as source:
        local = []
        for rel, member in product['members'](source, 'opt/mavergreen/clang22'):
            if member.issym() and member.linkname.startswith('../../'):
                check_link(root, rel, member)
            else:
                local.append((rel, member))
        product['compare'](source, root, local)


if __name__ == '__main__':
    main(*sys.argv[1:])

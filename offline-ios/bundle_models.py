#!/usr/bin/env python3
"""Download the pinned VoiceStudio phone models and lay them out for the app bundle.

Output layout (copied into VoiceStudio.app/BundledModels):
    <out>/<model-id>/<file path>      every catalogue file, size + SHA-256 checked
    <out>/<model-id>/verified.json    {path: sha256}, read by ModelStore.installed()

The app then treats these models as installed and never downloads them, so the
IPA works with no network connection.

Usage:
    python3 bundle_models.py --catalogue voicestudio/mobile/contract/models.json \
        --contract voicestudio/mobile/contract --out BundledModels --models all
"""
import argparse
import hashlib
import json
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path, PurePosixPath


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b''):
            value.update(chunk)
    return value.hexdigest()


def safe_relative(path):
    pure = PurePosixPath(path)
    if pure.is_absolute() or '..' in pure.parts or not pure.parts:
        raise SystemExit('Unsafe catalogue path: ' + path)
    return Path(*pure.parts)


def fetch(job):
    model, file, out, contract = job
    target = out / model['id'] / safe_relative(file['path'])
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists() and target.stat().st_size == file['size'] and digest(target) == file['sha256']:
        return file['path']
    if file.get('bundled'):
        shutil.copy2(contract / safe_relative(file['bundled']), target)
    else:
        part = target.with_name(target.name + '.part')
        urls = []
        if file.get('url'):
            urls.append(file['url'])
        for host in ('huggingface.co', 'hf-mirror.com'):
            urls.append('https://%s/%s/resolve/%s/%s' % (host, model['repo'], model['revision'], file['path']))
        for url in urls:
            result = subprocess.run(['curl', '--fail', '--location', '--retry', '4', '--retry-delay', '5',
                                     '--connect-timeout', '30', '--max-time', '3600', '--silent',
                                     '--show-error', url, '-o', str(part)])
            if result.returncode == 0 and part.exists() and part.stat().st_size == file['size']:
                part.replace(target)
                break
        else:
            part.unlink(missing_ok=True)
            raise RuntimeError('Download failed: %s/%s' % (model['id'], file['path']))
    if target.stat().st_size != file['size'] or digest(target) != file['sha256']:
        target.unlink(missing_ok=True)
        raise RuntimeError('Checksum failed: %s/%s' % (model['id'], file['path']))
    return file['path']


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--catalogue', required=True, type=Path)
    parser.add_argument('--contract', required=True, type=Path)
    parser.add_argument('--out', required=True, type=Path)
    parser.add_argument('--models', default='all', help='"all", "core", or comma-separated model ids')
    args = parser.parse_args()

    models = json.loads(args.catalogue.read_text(encoding='utf-8'))['models']
    by_id = {m['id']: m for m in models}
    core = ['kokoro-multi-int8', 'kitten-mini-en-fp16', 'whisper-base-int8', 'zipformer-en-20m-int8',
            'zipvoice-distill-int8-zh-en']
    if args.models == 'all':
        wanted = [m['id'] for m in models]
    elif args.models == 'core':
        wanted = [i for i in core if i in by_id]
    else:
        wanted = [i.strip() for i in args.models.split(',') if i.strip()]
    unknown = [i for i in wanted if i not in by_id]
    if unknown:
        raise SystemExit('Unknown model ids: %s\nAvailable: %s' % (', '.join(unknown), ', '.join(by_id)))

    total = sum(f['size'] for i in wanted for f in by_id[i]['files'])
    print('Bundling %d models (%.2f GB): %s' % (len(wanted), total / 1e9, ', '.join(wanted)), flush=True)

    args.out.mkdir(parents=True, exist_ok=True)
    jobs = [(by_id[i], f, args.out, args.contract) for i in wanted for f in by_id[i]['files']]
    with ThreadPoolExecutor(max_workers=4) as pool:
        for path in pool.map(fetch, jobs):
            print('  ok', path, flush=True)

    for model_id in wanted:
        model = by_id[model_id]
        hashes = {f['path']: f['sha256'] for f in model['files']}
        (args.out / model_id / 'verified.json').write_text(json.dumps(hashes, sort_keys=True), encoding='utf-8')
    print('Done.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except RuntimeError as error:
        print(error, file=sys.stderr)
        sys.exit(1)

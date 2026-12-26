#!/usr/bin/env python3
"""Tạo website/sidestore.json, nguồn cập nhật của Spytify cho SideStore trên iPhone.

Chạy không tham số: lấy file .ipa trong bản phát hành công khai mới nhất trên GitHub.
Chạy thử:           sidestore_source.py <file.ipa> <link tải> <ngày>

SideStore từ chối cài nếu version, bundleIdentifier hoặc quyền riêng tư ghi ở đây khác
với file .ipa, nên các giá trị đó được đọc thẳng từ .ipa.
"""
import json
import os
import plistlib
import re
import sys
import tempfile
import urllib.request
import zipfile

REPO = 'anhdangtutien/Spytify'
SITE = 'https://www.spytify.stream'
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'website', 'sidestore.json')


def get(url):
    headers = {'User-Agent': 'sidestore-source'}
    token = os.environ.get('GITHUB_TOKEN')
    if token and url.startswith('https://api.github.com/'):
        headers['Authorization'] = 'Bearer ' + token
    return urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=120)


def app_entry(ipa, url, date, label=None):
    with zipfile.ZipFile(ipa) as z:
        name = next(n for n in z.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist', n))
        info = plistlib.loads(z.read(name))
    if not label:
        with open(os.path.join(ROOT, 'app', 'lib', 'app_version.dart'), encoding='utf-8') as f:
            label = re.search(r"kSpytifyVersionLabel = '([^']+)'", f.read())[1]
    return {
        'name': 'Spytify',
        'bundleIdentifier': info['CFBundleIdentifier'],
        'developerName': 'anhdangtutien',
        'subtitle': 'Play music, talk, watch together.',
        'localizedDescription': 'A free music player for your files, YouTube, SoundCloud and Audius, with no ads. '
                                'Open Spy Jam to talk and listen with friends.',
        'iconURL': SITE + '/assets/spytify-ios.png',
        'tintColor': '#FF4163',
        'category': 'entertainment',
        'versions': [{
            # Không ghi buildVersion: SideStore coi nguồn có trường đó là app đã công chứng và chặn lại.
            'version': info['CFBundleShortVersionString'],
            'marketingVersion': label,
            'date': date,
            'localizedDescription': 'Spytify %s. Release notes: https://github.com/%s/releases' % (label, REPO),
            'downloadURL': url,
            'size': os.path.getsize(ipa),
            'minOSVersion': info.get('MinimumOSVersion', '15.0'),
        }],
        'appPermissions': {
            'entitlements': [],
            'privacy': {k: v for k, v in sorted(info.items()) if k.endswith('UsageDescription')},
        },
    }


def main():
    apps = []
    if len(sys.argv) == 4:
        apps = [app_entry(*sys.argv[1:])]
    else:
        with get('https://api.github.com/repos/%s/releases/latest' % REPO) as r:
            release = json.load(r)
        asset = next((a for a in release.get('assets', []) if a['name'].endswith('.ipa')), None)
        if asset:
            with tempfile.NamedTemporaryFile(suffix='.ipa') as tmp:
                with get(asset['browser_download_url']) as r:
                    while chunk := r.read(1 << 20):
                        tmp.write(chunk)
                tmp.flush()
                # Nhãn lấy từ tên bản phát hành, vì main có thể đã ghi số của bản kế tiếp.
                label = re.sub(r'^Spytify\s+', '', release.get('name') or '')
                apps = [app_entry(tmp.name, asset['browser_download_url'], release['published_at'], label)]
        else:
            print('Bản phát hành mới nhất chưa có file .ipa')
    source = {
        'name': 'Spytify',
        'subtitle': 'Official Spytify builds for iPhone and iPad.',
        'iconURL': SITE + '/assets/spytify-ios.png',
        'website': SITE,
        'tintColor': '#FF4163',
        'sourceURL': SITE + '/sidestore.json',
        'apps': apps,
        'news': [],
    }
    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(source, f, ensure_ascii=False, indent=2)
        f.write('\n')
    print('Đã ghi', OUT, [a['versions'][0]['version'] for a in apps])


if __name__ == '__main__':
    main()

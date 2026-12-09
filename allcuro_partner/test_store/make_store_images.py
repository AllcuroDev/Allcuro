#!/usr/bin/env python3
"""Plain (1080x1920, top of the screen) and framed Play Store images from the
raw screens written by store_screenshots_test.dart.

usage (from allcuro_partner/): python3 test_store/make_store_images.py
"""
import os
import subprocess
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..', '..', 'store_assets', 'play', 'partner'))

SHOTS = [
    ('01_role_select', 'Healthcare, Made Simple.', 'Join ALLCURO as a care partner'),
    ('02_nurse_home', 'Get visits near you', 'Freelance or full-time, your choice'),
    ('03_schedule', 'Your visits, organised', 'Patient, address & time in one place'),
    ('04_visit_report', 'Record vitals & notes', 'Report shared with the family'),
    ('05_earnings', 'Track your earnings', 'Payouts straight to your bank'),
    ('06_public_profile', 'Show families your skills', 'Languages, skills & availability'),
    ('07_centre_requests', 'Manage admissions', 'Accept, decline or waitlist'),
    ('08_centre_rooms', 'Rooms & beds at a glance', 'Live occupancy for your centre'),
]


def main():
    os.makedirs(os.path.join(OUT, 'plain'), exist_ok=True)
    for name, caption, sub in SHOTS:
        raw = os.path.join(OUT, 'raw', f'{name}.png')
        img = Image.open(raw).convert('RGB')
        assert img.size == (1080, 2100), (name, img.size)
        img.crop((0, 0, 1080, 1920)).save(os.path.join(OUT, 'plain', f'{name}.png'), optimize=True)
        subprocess.run(
            [sys.executable, os.path.join(HERE, 'frame.py'), raw, os.path.join(OUT, f'{name}.png'), caption, sub],
            check=True,
        )
        print('ok', name)


if __name__ == '__main__':
    main()

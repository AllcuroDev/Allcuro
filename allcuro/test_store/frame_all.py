#!/usr/bin/env python3
"""Frames the customer-app store screenshots (run after the Flutter harness).

    cd allcuro
    flutter test test_store/store_screenshots_test.dart
    python3 test_store/frame_all.py [path/to/frame.py]

Reads  ../store_assets/play/customer/raw/0N_<name>.png   (1080x2100)
Writes ../store_assets/play/customer/0N_<name>.png       (1080x1920, caption + phone)

frame.py is the brand framer (PIL); pass its path if it is not next to this
file or in the default scratchpad location.
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..', '..', 'store_assets', 'play', 'customer'))
CANDIDATES = [
    os.path.join(HERE, 'frame.py'),
    '/private/tmp/claude-501/s/042540322099/scratchpad/store/frame.py',
]

SHOTS = [
    ('01_home.png', 'Healthcare, Made Simple.', 'Nurses, doctors & physios at home'),
    ('02_professionals.png', 'Verified professionals', 'Registration & ID checked'),
    ('03_nurse_detail.png', "Know who's coming", 'Experience, skills & ratings'),
    ('04_booking.png', 'Book in a few taps', 'Pick a service, date & time'),
    ('05_visit_in_progress.png', 'Safe, tracked visits', 'Visits start only with your OTP'),
    ('06_visit_report.png', 'A report after every visit', 'Vitals & notes from your nurse'),
    ('07_care_centre.png', 'Find the right care centre', 'Compare rooms, services & care'),
    ('08_equipment.png', 'Rent medical equipment', 'Beds, oxygen, wheelchairs & more'),
]


def main():
    framer = sys.argv[1] if len(sys.argv) > 1 else next((c for c in CANDIDATES if os.path.exists(c)), None)
    if not framer:
        sys.exit('frame.py not found; pass its path')
    for name, caption, sub in SHOTS:
        raw = os.path.join(OUT, 'raw', name)
        if not os.path.exists(raw):
            print('missing', raw)
            continue
        subprocess.run([sys.executable, framer, raw, os.path.join(OUT, name), caption, sub], check=True)
        print('framed', os.path.join(OUT, name))


if __name__ == '__main__':
    main()

import 'package:flutter/material.dart';
import 'remote_art.dart';

/// Colour pair for a care tile: a soft [wash] behind the artwork and a deep
/// [ink] for text that goes with it.
class CareTone {
  final Color ink;
  final Color wash;

  const CareTone(this.ink, this.wash);

  static const nursing = CareTone(Color(0xFF26593B), Color(0xFFE7F4EB));
  static const mother = CareTone(Color(0xFFBE185D), Color(0xFFFDEEF4));
  static const elder = CareTone(Color(0xFFB45309), Color(0xFFFEF3E2));
  static const physio = CareTone(Color(0xFF1D4ED8), Color(0xFFEAF0FE));
  static const doctor = CareTone(Color(0xFF6D28D9), Color(0xFFF2EDFE));
  static const diagnostics = CareTone(Color(0xFF0E7490), Color(0xFFE4F5F9));
  static const wellness = CareTone(Color(0xFF0F766E), Color(0xFFE3F5F2));
  static const centre = CareTone(Color(0xFF0369A1), Color(0xFFE6F3FB));
  static const caregiver = CareTone(Color(0xFFC2410C), Color(0xFFFFEFE6));
  static const neutral = CareTone(Color(0xFF334155), Color(0xFFF1F5F9));

  /// Tone for a `MasterServiceItem.mainCategory`.
  static CareTone forCategory(String mainCategory) {
    final c = mainCategory.toLowerCase();
    if (c.contains('nurs')) return nursing;
    if (c.contains('mother') || c.contains('baby')) return mother;
    if (c.contains('elder')) return elder;
    if (c.contains('physio')) return physio;
    if (c.contains('doctor')) return doctor;
    if (c.contains('diag')) return diagnostics;
    if (c.contains('well')) return wellness;
    if (c.contains('hospital') || c.contains('companion')) return wellness;
    return nursing;
  }
}

/// ALLCURO care artwork, served from Supabase Storage (`service-images`
/// bucket, mirrored in the repo's `supabase_icons/`). Each value is a bucket
/// path; draw it with [CareIcon], [CareIconTile] or [RemoteArt.path].
class CareIcons {
  CareIcons._();

  static String _srv(String name) => 'services/$name.png';
  static String _cat(String name) => 'categories/$name.png';

  // Categories
  static final nursing = _cat('nursing');
  static final motherBaby = _cat('mother_baby');
  static final elderCare = _cat('elder_care');
  static final physio = _cat('physio');
  static final doctor = _srv('doctor');
  static final careCentre = _cat('care_centre');
  static final caregiver = _srv('caregiver');
  static final seeAll = _cat('see_all');
  static final diagnostics = _cat('diagnostics');

  // Services
  static final wheelchair = _srv('wheelchair');
  static final nutrition = _srv('nutrition');
  static final bath = _srv('bath');
  static final spongeBath = _srv('sponge_bath');
  static final toilet = _srv('toilet');
  static final diaper = _srv('diaper');
  static final grooming = _srv('grooming');
  static final feeding = _srv('feeding');
  static final walker = _srv('walker');
  static final companionship = _srv('companionship');
  static final medReminder = _srv('med_reminder');
  static final vitals = _srv('vitals');
  static final bpSugar = _srv('bp_sugar');
  static final memory = _srv('memory');
  static final bed = _srv('bed');
  static final homeNurse = _srv('home_nurse');
  static final injection = _srv('injection');
  static final ivDrip = _srv('iv_drip');
  static final bandage = _srv('bandage');
  static final patch = _srv('patch');
  static final urineBag = _srv('urine_bag');
  static final catheter = _srv('catheter');
  static final nasalTube = _srv('nasal_tube');
  static final scissors = _srv('scissors');
  static final nebulizer = _srv('nebulizer');
  static final ecg = _srv('ecg');
  static final bloodDrop = _srv('blood_drop');
  static final lungs = _srv('lungs');
  static final airflow = _srv('airflow');
  static final pouch = _srv('pouch');
  static final clipboard = _srv('clipboard');
  static final dumbbell = _srv('dumbbell');
  static final brain = _srv('brain');
  static final medKit = _srv('med_kit');
  static final mother = _srv('mother');
  static final pregnancy = _srv('pregnancy');
  static final heartbeat = _srv('heartbeat');
  static final clean = _srv('clean');
  static final baby = _srv('baby');
  static final babyBath = _srv('baby_bath');
  static final onesie = _srv('onesie');
  static final bottle = _srv('bottle');
  static final brush = _srv('brush');

  static final _byService = <String, String>{
    'assisted-bathing': bath,
    'sponge-bath': spongeBath,
    'toileting-assistance': toilet,
    'diaper-change-hygiene': diaper,
    'hair-wash-grooming': grooming,
    'feeding-assistance': feeding,
    'mobility-assistance': wheelchair,
    'companionship-visit': companionship,
    'hospital-visit-companion': companionship,
    'full-day-hospital-companion': caregiver,
    'admission-discharge-companion': clipboard,
    'medication-reminder': medReminder,
    'vital-signs-check': vitals,
    'bp-blood-sugar-check': bpSugar,
    'dementia-support-visit': memory,
    'bedridden-care-visit': bed,
    'nurse-home-visit': homeNurse,
    'injection-administration': injection,
    'iv-medication-administration': ivDrip,
    'iv-infusion': ivDrip,
    'wound-dressing': bandage,
    'pressure-injury-dressing': patch,
    'catheter-care': urineBag,
    'foley-catheter-insertion': catheter,
    'ryle-s-tube-care': nasalTube,
    'ryle-s-tube-insertion': nasalTube,
    'suture-staple-removal': scissors,
    'nebulization': nebulizer,
    'ecg-at-home': ecg,
    'blood-sample-collection': bloodDrop,
    'tracheostomy-care': lungs,
    'suctioning': airflow,
    'colostomy-care': pouch,
    'physiotherapy-assessment': clipboard,
    'general-physiotherapy': dumbbell,
    'elder-mobility-therapy': walker,
    'stroke-rehabilitation': brain,
    'ortho-pain-relief-physio': physio,
    'post-surgery-sports-rehab': dumbbell,
    'neuro-senior-care-physio': brain,
    'doctor-home-consultation': doctor,
    'geriatric-home-consultation': medKit,
    'dietitian-consultation': nutrition,
    'lactation-consultation': mother,
    'antenatal-home-visit': pregnancy,
    'pregnancy-bp-monitoring': vitals,
    'fetal-heart-rate-check': heartbeat,
    'postnatal-mother-care': caregiver,
    'c-section-recovery-visit': bandage,
    'breastfeeding-support': mother,
    'postnatal-hygiene-support': clean,
    'newborn-home-assessment': baby,
    'baby-bath': babyBath,
    'newborn-hygiene-care': diaper,
    'umbilical-cord-care-education': onesie,
    'baby-feeding-support': bottle,
    'baby-grooming': brush,
    'mother-baby-2-hour-support': motherBaby,
  };

  /// Artwork for a `MasterServiceItem.id`; falls back to the nursing artwork.
  static String forService(String serviceId) => _byService[serviceId] ?? nursing;

  /// Files in the bucket's `services/` folder.
  static const serviceKeys = {
    'airflow',
    'baby',
    'baby_bath',
    'bandage',
    'bath',
    'bed',
    'blood_drop',
    'bottle',
    'bp_sugar',
    'brain',
    'brush',
    'caregiver',
    'catheter',
    'clean',
    'clipboard',
    'companionship',
    'diaper',
    'doctor',
    'dumbbell',
    'ecg',
    'feeding',
    'grooming',
    'heartbeat',
    'home_nurse',
    'injection',
    'iv_drip',
    'lungs',
    'med_kit',
    'med_reminder',
    'memory',
    'mother',
    'mother_baby',
    'nasal_tube',
    'nebulizer',
    'nutrition',
    'onesie',
    'patch',
    'pouch',
    'pregnancy',
    'scissors',
    'sponge_bath',
    'toilet',
    'urine_bag',
    'vitals',
    'walker',
    'wheelchair',
  };

  /// Files in the bucket's `categories/` folder.
  static const categoryKeys = {
    'care_centre',
    'caregiver',
    'diagnostics',
    'doctor',
    'elder_care',
    'equipment',
    'hospital_companion',
    'medicines',
    'mother_baby',
    'nursing',
    'order_medicine',
    'physio',
    'see_all',
    'wellness',
  };

  /// Artwork for a service: the admin's `icon` key when the bucket has it,
  /// else the per-service mapping.
  static String forItem(String serviceId, String iconKey) {
    if (serviceKeys.contains(iconKey)) return _srv(iconKey);
    if (categoryKeys.contains(iconKey)) return _cat(iconKey);
    return forService(serviceId);
  }
}

/// A single piece of care artwork at [size] (a Supabase Storage path from [CareIcons]).
class CareIcon extends StatelessWidget {
  final String asset;
  final double size;

  const CareIcon(this.asset, {super.key, this.size = 24});

  @override
  Widget build(BuildContext context) => RemoteArt.path(asset, width: size, height: size);
}

/// Soft-washed rounded tile holding a service's 3D artwork — used by every service grid.
class CareIconTile extends StatelessWidget {
  final String asset;
  final CareTone tone;
  final double width;
  final double height;
  final double radius;

  const CareIconTile({
    super.key,
    required this.asset,
    required this.tone,
    this.width = 64,
    this.height = 60,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone.wash,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: RemoteArt.path(asset, width: width * 0.88, height: height * 0.88),
    );
  }
}

/// 3D category illustrations (bucket paths in Supabase Storage).
class CareIllustrations {
  CareIllustrations._();

  static const nursing = 'categories/nursing.png';
  static const motherBaby = 'categories/mother_baby.png';
  static const elderCare = 'categories/elder_care.png';
  static const physio = 'categories/physio.png';
  static const doctor = 'categories/doctor.png';
  static const careCentre = 'categories/care_centre.png';
  static const caregiver = 'categories/caregiver.png';
  static const diagnostics = 'categories/diagnostics.png';
  static const wellness = 'categories/wellness.png';
  static const equipment = 'categories/equipment.png';
  static const seeAll = 'categories/see_all.png';
  static const hospitalCompanion = 'categories/hospital_companion.png';
  static const medicines = 'categories/medicines.png';

  /// 3D artwork for any service ID.
  static String forService(String serviceId) => CareIcons.forService(serviceId);
}

/// 3D category illustration — used by the home category grid.
class CareIllustrationTile extends StatelessWidget {
  final String asset;
  final double width;
  final double height;

  const CareIllustrationTile({super.key, required this.asset, this.width = 64, this.height = 60});

  @override
  Widget build(BuildContext context) => RemoteArt.path(asset, width: width, height: height);
}

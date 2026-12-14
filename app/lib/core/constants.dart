import 'package:flutter/material.dart';

const categoryList = <String>[
  'mobile_phones', 'wallets', 'bags', 'keys', 'jewellery', 'watches', 'books',
  'university_cards', 'identity_documents', 'electronic_devices', 'clothing', 'other',
];

const categoryIcons = <String, IconData>{
  'mobile_phones': Icons.smartphone,
  'wallets': Icons.account_balance_wallet,
  'bags': Icons.backpack,
  'keys': Icons.vpn_key,
  'jewellery': Icons.diamond,
  'watches': Icons.watch,
  'books': Icons.menu_book,
  'university_cards': Icons.badge,
  'identity_documents': Icons.credit_card,
  'electronic_devices': Icons.headphones,
  'clothing': Icons.checkroom,
  'other': Icons.category,
};

/// Suggested private questions per category: [question, kind]. kind: exact | review
const suggestedQuestions = <String, List<List<String>>>{
  'mobile_phones': [
    ['What is the phone wallpaper?', 'review'],
    ['Last 4 digits of the IMEI / serial number', 'exact'],
    ['What is the phone case like?', 'review'],
  ],
  'wallets': [
    ['Which card is inside the wallet?', 'review'],
    ['How much cash is inside?', 'exact'],
  ],
  'bags': [
    ['What is inside the main pocket?', 'review'],
    ['What is attached to the zip or keychain?', 'review'],
  ],
  'keys': [
    ['What is on the keychain?', 'review'],
    ['What brand is the key or remote?', 'exact'],
  ],
  'jewellery': [
    ['Is there an engraving or mark? What is it?', 'review'],
    ['Approximate weight', 'exact'],
  ],
  'watches': [
    ['What is written on the back of the watch?', 'review'],
    ['What colour is the strap?', 'exact'],
  ],
  'books': [
    ['What is written on the first page?', 'review'],
    ['Any name or note inside?', 'review'],
  ],
  'university_cards': [
    ['Which department or program is on the card?', 'review'],
  ],
  'identity_documents': [
    ['Last 2 letters of the holder\'s first name', 'exact'],
  ],
  'electronic_devices': [
    ['Last 4 digits of the serial number', 'exact'],
    ['Any sticker, scratch or crack? Where?', 'review'],
  ],
  'clothing': [
    ['What brand or size label is inside?', 'review'],
  ],
  'other': [
    ['Describe one mark only the owner would know', 'review'],
  ],
};

class PkCity {
  final String name, province;
  final double lat, lng;
  const PkCity(this.name, this.province, this.lat, this.lng);
}

const pkProvinces = <String>[
  'Punjab', 'Sindh', 'Khyber Pakhtunkhwa', 'Balochistan',
  'Islamabad Capital Territory', 'Gilgit-Baltistan', 'Azad Jammu & Kashmir',
];

/// Approximate city centres: used to centre the map and fill in the province.
const pkCities = <PkCity>[
  PkCity('Lahore', 'Punjab', 31.5204, 74.3587),
  PkCity('Faisalabad', 'Punjab', 31.4504, 73.1350),
  PkCity('Rawalpindi', 'Punjab', 33.5651, 73.0169),
  PkCity('Multan', 'Punjab', 30.1575, 71.5249),
  PkCity('Gujranwala', 'Punjab', 32.1877, 74.1945),
  PkCity('Sialkot', 'Punjab', 32.4945, 74.5229),
  PkCity('Sargodha', 'Punjab', 32.0836, 72.6711),
  PkCity('Bahawalpur', 'Punjab', 29.3956, 71.6836),
  PkCity('Karachi', 'Sindh', 24.8607, 67.0011),
  PkCity('Hyderabad', 'Sindh', 25.3960, 68.3578),
  PkCity('Sukkur', 'Sindh', 27.7052, 68.8574),
  PkCity('Peshawar', 'Khyber Pakhtunkhwa', 34.0151, 71.5805),
  PkCity('Abbottabad', 'Khyber Pakhtunkhwa', 34.1688, 73.2215),
  PkCity('Mardan', 'Khyber Pakhtunkhwa', 34.1986, 72.0404),
  PkCity('Quetta', 'Balochistan', 30.1798, 66.9750),
  PkCity('Gwadar', 'Balochistan', 25.1216, 62.3254),
  PkCity('Islamabad', 'Islamabad Capital Territory', 33.6844, 73.0479),
  PkCity('Gilgit', 'Gilgit-Baltistan', 35.9208, 74.3144),
  PkCity('Skardu', 'Gilgit-Baltistan', 35.2971, 75.6333),
  PkCity('Muzaffarabad', 'Azad Jammu & Kashmir', 34.3700, 73.4711),
];

PkCity? cityByName(String? n) {
  for (final c in pkCities) {
    if (c.name == n) return c;
  }
  return null;
}

final phoneRegex = RegExp(r'^(\+92|0)3[0-9]{9}$');

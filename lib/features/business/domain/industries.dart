/// Business industries (react-native/src/types/index.ts INDUSTRY_CATEGORIES).
/// The id is what is stored in `business.industry`.
typedef Industry = ({String id, String label, String emoji});

const List<Industry> kIndustries = [
  (id: 'retail', label: 'Retail & Shopping', emoji: '🛍'),
  (id: 'food', label: 'Food & Beverage', emoji: '🍽'),
  (id: 'beauty', label: 'Beauty & Wellness', emoji: '💅'),
  (id: 'health', label: 'Health & Medical', emoji: '🏥'),
  (id: 'tech', label: 'Technology & IT', emoji: '💻'),
  (id: 'finance', label: 'Finance & Accounting', emoji: '💰'),
  (id: 'legal', label: 'Legal Services', emoji: '⚖'),
  (id: 'education', label: 'Education & Training', emoji: '📚'),
  (id: 'construction', label: 'Construction & Property', emoji: '🏗'),
  (id: 'automotive', label: 'Automotive', emoji: '🚗'),
  (id: 'travel', label: 'Travel & Hospitality', emoji: '✈'),
  (id: 'entertainment', label: 'Entertainment & Events', emoji: '🎭'),
  (id: 'nonprofit', label: 'Non-profit & NGO', emoji: '🤝'),
  (id: 'freelance', label: 'Freelancer & Consulting', emoji: '💼'),
  (id: 'other', label: 'Other', emoji: '📋'),
];

/// "💻  Technology & IT" for a stored id; free text is shown as-is.
String? industryLabel(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final i in kIndustries) {
    if (i.id == id) return '${i.emoji}  ${i.label}';
  }
  return id;
}

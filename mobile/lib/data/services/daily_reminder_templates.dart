/// Data konstan 10 template pesan pengingat harian pukul 18.00.
///
/// Nada: santai-ramah, tanpa emoji, tanpa tanda seru, tanpa placeholder.
class DailyReminderTemplate {
  final int id;
  final String title;
  final String body;

  const DailyReminderTemplate({
    required this.id,
    required this.title,
    required this.body,
  });
}

const List<DailyReminderTemplate> dailyReminderTemplates = [
  DailyReminderTemplate(
    id: 1,
    title: 'Halo, selamat sore',
    body: 'Yuk intip lagi rencana uang hari ini. Ada yang perlu dicatat?',
  ),
  DailyReminderTemplate(
    id: 2,
    title: 'Waktunya cek dompet',
    body:
        'Sebelum malam, catat dulu jajan dan belanja hari ini biar nggak lupa.',
  ),
  DailyReminderTemplate(
    id: 3,
    title: 'Belanja hari ini?',
    body:
        'Cek daftar rencana belanjamu, siapa tahu ada yang perlu dibeli sekarang.',
  ),
  DailyReminderTemplate(
    id: 4,
    title: 'Tagihan aman?',
    body: 'Intip tagihan yang mendekati jatuh tempo, biar tenang sampai besok.',
  ),
  DailyReminderTemplate(
    id: 5,
    title: 'Catatan sore',
    body:
        'Lima menit saja untuk mencatat pengeluaran hari ini. Besok kamu bakal berterima kasih.',
  ),
  DailyReminderTemplate(
    id: 6,
    title: 'Uangmu hari ini',
    body: 'Sudah ke mana saja uangnya? Yuk lihat ringkasannya.',
  ),
  DailyReminderTemplate(
    id: 7,
    title: 'Mampir sebentar',
    body: 'Ada transaksi yang belum sempat dicatat? Masih sempat kok.',
  ),
  DailyReminderTemplate(
    id: 8,
    title: 'Rencana vs kenyataan',
    body:
        'Belanjaan hari ini sesuai rencana? Kalau ada yang berubah, catat sekalian.',
  ),
  DailyReminderTemplate(
    id: 9,
    title: 'Tutup hari dengan rapi',
    body: 'Cek saldo dompet dan pastikan semuanya cocok sebelum istirahat.',
  ),
  DailyReminderTemplate(
    id: 10,
    title: 'Sore yang tenang',
    body: 'Sedikit demi sedikit, catatanmu makin rapi. Lanjut hari ini?',
  ),
];

/// Cari template berdasarkan ID (1-10). Fallback ke template pertama bila tidak ditemukan.
DailyReminderTemplate findDailyReminderTemplate(int id) {
  for (final template in dailyReminderTemplates) {
    if (template.id == id) return template;
  }
  return dailyReminderTemplates.first;
}

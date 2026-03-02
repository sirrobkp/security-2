class SecuritySettings {
  bool homeModeEnabled;
  bool streetModeEnabled;
  double motionThreshold;
  double panicThreshold;
  bool audioAnalysisEnabled;
  bool pocketDetectionEnabled;
  bool soundAlarmEnabled;
  bool twilioEnabled;
  String twilioAccountSid;
  String twilioAuthToken;
  String twilioFromNumber;

  SecuritySettings({
    this.homeModeEnabled = true,
    this.streetModeEnabled = false,
    this.motionThreshold = 25.0,
    this.panicThreshold = 15.0,
    this.audioAnalysisEnabled = true,
    this.pocketDetectionEnabled = true,
    this.soundAlarmEnabled = true,
    this.twilioEnabled = false,
    this.twilioAccountSid = '',
    this.twilioAuthToken = '',
    this.twilioFromNumber = 'whatsapp:+14155238886',
  });

  Map<String, dynamic> toJson() => {
    'homeModeEnabled': homeModeEnabled,
    'streetModeEnabled': streetModeEnabled,
    'motionThreshold': motionThreshold,
    'panicThreshold': panicThreshold,
    'audioAnalysisEnabled': audioAnalysisEnabled,
    'pocketDetectionEnabled': pocketDetectionEnabled,
    'soundAlarmEnabled': soundAlarmEnabled,
    'twilioEnabled': twilioEnabled,
    'twilioAccountSid': twilioAccountSid,
    'twilioAuthToken': twilioAuthToken,
    'twilioFromNumber': twilioFromNumber,
  };

  factory SecuritySettings.fromJson(Map<String, dynamic> json) {
    return SecuritySettings(
      homeModeEnabled: json['homeModeEnabled'] ?? true,
      streetModeEnabled: json['streetModeEnabled'] ?? false,
      motionThreshold: json['motionThreshold'] ?? 25.0,
      panicThreshold: json['panicThreshold'] ?? 15.0,
      audioAnalysisEnabled: json['audioAnalysisEnabled'] ?? true,
      pocketDetectionEnabled: json['pocketDetectionEnabled'] ?? true,
      soundAlarmEnabled: json['soundAlarmEnabled'] ?? true,
      twilioEnabled: json['twilioEnabled'] ?? false,
      twilioAccountSid: json['twilioAccountSid'] ?? '',
      twilioAuthToken: json['twilioAuthToken'] ?? '',
      twilioFromNumber: json['twilioFromNumber'] ?? 'whatsapp:+14155238886',
    );
  }
}
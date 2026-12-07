abstract final class AppRoutePaths {
  // Primary (tab)
  static const home = '/';
  static const list = '/list';
  static const ai = '/ai';
  static const aiSessions = '/ai/sessions';
  static const campus = '/campus';
  static const campusScore = '/campus/score';
  static const campusTimetable = '/campus/timetable';
  static const campusSeatReservation = '/campus/seat-reservation';
  static const campusSportsReservation = '/campus/sports-reservation';
  static const campusSportsReservationSession =
      '/campus/sports-reservation/session';
  static const campusSportsReservationCheckout =
      '/campus/sports-reservation/checkout';
  static const campusSportsReservationOrder =
      '/campus/sports-reservation/order';
  static const campusLuojiaEcard = '/campus/luojia-ecard';
  static const campusEcardPaymentCode = '/campus/ecard-payment-code';
  static const campusEmptyClassroom = '/campus/empty-classroom';
  static const campusAllSchoolTimetable = '/campus/all-school-timetable';
  static const campusAllSchoolTimetableHead =
      '/campus/all-school-timetable/head';
  static const campusAllSchoolTimetableClass =
      '/campus/all-school-timetable/class';
  static const campusCourseReview = '/campus/course-review';
  static const campusCourseReviewSubject = '/campus/course-review/subject';
  static const campusCourseReviewWrite = '/campus/course-review/write';
  static const campusCourseReviewWallet = '/campus/course-review/wallet';
  static const info = '/info';
  static const infoMarket = '/info/market';

  static const campusStudyMaterials = '/campus/study-materials';
  static const campusStudyMaterialSearch =
      '$campusStudyMaterials/search';

  static String campusStudyMaterialCourse(String courseId) =>
      '$campusStudyMaterials/course/${Uri.encodeComponent(courseId)}';

  static String campusStudyMaterialFile(String courseId, String path) =>
      '$campusStudyMaterials/file/${Uri.encodeComponent(courseId)}'
      '?path=${Uri.encodeComponent(path)}';

  static const openclaw = '/openclaw';
  static const openclawSessions = '/openclaw/sessions';

  static String infoFeed(String feedId) =>
      '$info/feed/${Uri.encodeComponent(feedId)}';

  static String infoArticle(String feedId, int articleId) =>
      '${infoFeed(feedId)}/article/$articleId';
  static const campusTimetableManage = '/campus/timetable/manage';
  static const campusTimetableImportWhu = '/campus/timetable/import/whu';
  static const campusTimetableImportWakeup = '/campus/timetable/import/wakeup';
  static const settings = '/settings';

  // Secondary (standard pages)
  static const itemEditorFlow = '/item-editor/flow';
  static const itemDetail = '/item-detail';
  static const whuAccount = '/account/whu';
  static const whuAccountLogin = '/account/whu/login';
  static const luotopiaLogin = '/account/luotopia/login';
  static const luotopiaAccount = '/account/luotopia';
  static const luotopiaAccountSettings = '/account/luotopia/settings';
  static const luotopiaUsername = '/account/luotopia/settings/username';
  static const luotopiaPassword = '/account/luotopia/settings/password';
  static const luotopiaPhone = '/account/luotopia/settings/phone';
  static const luotopiaEmail = '/account/luotopia/settings/email';
  static const luotopiaWechat = '/account/luotopia/settings/wechat';
  static const luotopiaQQ = '/account/luotopia/settings/qq';
  static const luotopiaDevices = '/account/luotopia/devices';
  static const settingsGeneral = '/settings/general';
  static const settingsNavigation = '/settings/navigation';
  static const settingsDataUpdates = '/settings/data-updates';
  static const settingsHome = '/settings/home';
  static const settingsTimeGrid = '/settings/time-grid';
  static const settingsCourseGrid = '/settings/course-grid';
  static const settingsAi = '/settings/ai';

  // Modal (full-screen overlay flow)
  static const repeatSettings = '/item-editor/repeat-settings';
  static const reminderSettings = '/item-editor/reminder-settings';
}

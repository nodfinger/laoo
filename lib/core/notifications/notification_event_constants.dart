/// ลำดับเหตุการณ์มาตรฐานที่ใช้เลือกการแจ้งเตือนหลังอนุมัติ
/// เก็บเป็น const เพื่อให้หน้าจอเอกสารและหน้าจอแจ้งเตือนใช้ชุดเดียวกัน
class NotificationWorkflowEvents {
  const NotificationWorkflowEvents._();

  static const receiveWork = 'RECEIVE_WORK';
  static const assignResponsibility = 'ASSIGN_RESPONSIBILITY';
  static const startWork = 'START_WORK';
  static const returned = 'RETURNED';
  static const paused = 'PAUSED';
  static const sendEvaluation = 'SEND_EVALUATION';
  static const completed = 'COMPLETED';
  static const acknowledged = 'ACKNOWLEDGED';
  static const closeOnAssigneeSave = 'CLOSE_ON_ASSIGN_SAVE';

  static const ordered = <String>[
    receiveWork,
    assignResponsibility,
    startWork,
    returned,
    paused,
    completed,
    sendEvaluation,
    acknowledged,
  ];

  static const labels = <String, String>{
    receiveWork: 'รับงาน',
    assignResponsibility: 'กำหนดผู้รับผิดชอบ',
    startWork: 'เริ่มงาน',
    returned: 'ตีกลับ',
    paused: 'หยุดชั่วคราว',
    sendEvaluation: 'ส่งประเมิน',
    completed: 'ปิดงาน',
    acknowledged: 'รับทราบ',
    closeOnAssigneeSave: 'บันทึกพร้อมปิดงาน',
  };
}

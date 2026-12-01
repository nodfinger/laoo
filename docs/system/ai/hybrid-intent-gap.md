# Gap Analysis ก่อนพัฒนา Hybrid Intent สำหรับ AI Meeting

ตรวจซอร์สของ run-updated วันที่ 27 พฤศจิกายน 2026 ข้อค้นพบต่อไปนี้เป็นสถานะก่อนแก้โค้ด การลงทะเบียนในซอร์สกับการเปิดใช้รายบริษัทเป็นคนละเงื่อนไข

| ขอบเขต | สิ่งที่พบ | งานที่ต้องเติม |
|---|---|---|
| การเลือก Skill | AssistantCapabilitiesController.ClassifyMessage เทียบตัวอย่างหลัง normalize แล้วตรวจคำสำคัญของเมนูช่วยเหลือ จากนั้นส่ง prompt ไป Ollama และแปลงคำตอบคำเดียวผ่านรายการคงที่ | ใช้ตัวจำแนกเดียวกับหน้า Test เพิ่ม fuzzy และ cosine similarity ของ embedding ให้โมเดลเลือกจากรายชื่อที่อนุญาต ถ้ากำกวมให้ถาม |
| Agent Builder และสิทธิ์ | หน้า ai_agents_page และ ai_capabilities_page ตั้งค่า Agent และตัวอย่างรายบริษัท Router ผูก capability ที่ลงทะเบียนกับ Agent ส่วน AssistantCapabilityAccess ตรวจบริษัท บทบาท เมนู และ action | ใช้ทะเบียนเดิมสำหรับข้อมูลอธิบาย ตัวอย่างบวกและลบ ตรวจสิทธิ์อีกครั้งเมื่อดำเนินการ |
| โมเดล | LocalAssistantModel เรียก /api/generate บน IPv4 loopback ปิด proxy และ redirect ในคลังเครื่องพบ manifest ของ Qwen สามรุ่น ยังไม่พบ embedding model เฉพาะทาง และพอร์ต 11434 ไม่ตอบระหว่างตรวจ | ทดสอบ retrieval ภาษาไทยกับโมเดลจริง แยกผล embedding กับ LLM และรายงานกรณีโมเดลไม่พร้อม |
| บริบทและข้อมูลที่ขาด | AssistantMessage รับ text, selectedCapability และ expectedCapabilities ฝั่ง Flutter มีสถานะรอข้อมูลเฉพาะงาน เช่น วันและเวลาตรวจห้องว่าง | เก็บพารามิเตอร์ระหว่างข้อความภายในบทสนทนา แยกปฏิเสธ/เปลี่ยนเรื่อง ตรวจวันที่ เวลา ห้องและรายการจองกับข้อมูลจริง |
| ทดสอบและเรียนรู้ | เมนู 64001 มี TestIntent ใช้ prompt คนละชุดกับ Chat ส่วน ChatReviewController มี prepare, test, approve, reject และบันทึกตัวอย่างลง ExamplesJson มีการตรวจหลักฐานการทดสอบ | ใช้หน้าจอเดิม ทดสอบคำผิด คำย่อ ภาษาพูด คำปฏิเสธและคำกำกวม เพิ่มผลโมเดลและการทำงานใน Audit แยกรายบริษัท |
| ตรวจห้องว่าง | MeetingAssistantAgent มี availability, own_bookings และ invitations ตัวค้นห้องว่างเรียก AssistantMeetingController | ส่งข้อมูลวันที่/เวลาที่ทราบแล้วจาก classifier และถามเฉพาะส่วนที่ยังขาด |
| จอง เปลี่ยนเวลา ยกเลิก | MeetingRoomBookingController มี Create, Update, Delete รวมสิทธิ์รายรายการ ตรวจสถานะ ตารางชนและสายอนุมัติ แต่ยังไม่มีสาม Skill นี้ใน MeetingAssistantAgent | เพิ่ม Skill แยก CREATE/EDIT/DELETE เชื่อมขั้นยืนยันของระบบห้องประชุม ห้ามถือผลจำแนกเป็นคำยืนยัน |

การทดสอบต้องวัดทั้ง Skill, พารามิเตอร์, การถามกลับ และจำนวนการเขียนข้อมูล ก่อนยืนยันต้องเป็นศูนย์ รวมกรณีผู้ใช้ไม่มีสิทธิ์ สิทธิ์เปลี่ยนระหว่างสนทนา การเลือกการจองผิดบริษัท และการส่งคำยืนยันซ้ำ

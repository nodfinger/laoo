# ระบบส่วนกลาง

- `TDADMainMenu.AllowResponsibleOrgUnit` ระบุว่าเมนูรองรับการกำหนดฝ่ายหรือแผนกผู้รับผิดชอบโดยตรงหรือไม่ (`0` ไม่รองรับเป็นค่าเริ่มต้น, `1` รองรับ) ค่านี้เป็นข้อมูลกำกับเมนู ไม่ใช่สิทธิ์ผู้ใช้และยังไม่ส่งงานอัตโนมัติ
- `TDADMainMenu.SendToNotificationSystem` ระบุว่าหน้าจอส่งข้อมูลเข้าระบบแจ้งเตือนหรือไม่ (`0` ไม่ส่งเป็นค่าเริ่มต้น, `1` ส่ง) ค่านี้เป็นข้อมูลกำกับเมนู การส่งจริงต้องเชื่อมเหตุการณ์ ผู้รับ และสิทธิ์ของระบบแจ้งเตือน
- `TDSTCompanyNotificationRecipient` เก็บผู้รับแจ้งเตือนรายบริษัท/เมนู/เหตุการณ์ โดยรองรับ `DIVISION`, `DEPARTMENT` และ `EMPLOYEE`; ตอนเกิดเหตุการณ์ให้ขยายเป็นผู้ใช้ที่ยังใช้งานและหักรายการซ้ำก่อนสร้าง Notification
- `TDADMainMenu.AllowDivisionWorkView` และ `AllowDepartmentWorkView` ระบุแยกกันว่าหน้าจอรองรับแสดงงานระดับฝ่ายและแผนกหรือไม่ (`0` เป็นค่าเริ่มต้น, `1` รองรับ) เป็นข้อมูลกำกับเมนู ไม่ใช่สิทธิ์ผู้ใช้และไม่เปลี่ยนกติกาการเข้าถึงที่มีอยู่
- หน้ากำหนดค่าระบบบริษัท `05001` อ่านตัวเลือกหน้าแรกจาก `HomePage:Options` ใน `appsettings.json` โดยให้เลือกเฉพาะ `1: Login` และ `4: Intranet` จนกว่าผู้ใช้สั่งเปลี่ยน หากค่าปัจจุบันเป็นรูปแบบอื่นให้คงไว้จนกว่าผู้ใช้เลือกและบันทึกค่าใหม่ ผู้มีสิทธิ์แก้ไขหน้ากำหนดค่าระบบเปลี่ยนค่าได้ด้วยปุ่มบันทึกของหน้า ค่านี้เป็นค่ากลางร่วมทุกบริษัทและใช้เมื่อเปิด URL ก่อน Login

## ตั้งค่า OCR นามบัตร — ผู้ตรวจสอบ

เมนู `55001` กำหนดวิธีตรวจสอบแยกสำหรับลูกค้า/ผู้ติดต่อและผู้ขาย/ผู้ติดต่อ โดยเลือกตามสายงานหรือระบุพนักงานที่มีบัญชีใช้งานได้หลายคน โครงสร้างองค์กรแบบมีฝ่ายเลือกตรวจระดับฝ่ายหรือแผนกได้ ส่วนโครงสร้างที่ไม่มีฝ่ายใช้ระดับแผนก การตั้งค่านี้ใช้กำหนดผู้ตรวจสอบเมื่อผู้ทำรายการส่งนามบัตรตรวจ การอ่านและบันทึกตรวจสิทธิ์ `VIEW`/`EDIT` ของเมนู `55001` ตามลำดับ

ปุ่มบันทึกของหน้าบันทึกค่า OCR และการตั้งค่าผู้ตรวจสอบทั้งสองประเภทเป็น Transaction เดียว หากตรวจข้อมูลหรือบันทึกส่วนใดไม่สำเร็จจะไม่เปลี่ยนข้อมูลส่วนอื่น

## ข้อมูลลูกค้า/ผู้ติดต่อ — นำเข้าจากนามบัตร

เมนู `55002` เปิดส่วนอ่านนามบัตรแก่ผู้มีสิทธิ์ `CREATE` ให้ตรวจแก้และเลือกเชื่อมลูกค้าเดิมหรือสร้างลูกค้าใหม่ก่อนบันทึกแบบร่างพร้อมภาพ การสร้างลูกค้าใหม่หลังตรวจสอบต้องผ่านสิทธิ์และเงื่อนไขระบบขายของเมนู `09001` เพิ่มเติม รหัสลูกค้ารูปแบบ `OCR` ตามด้วยเลขเจ็ดหลักถูกสร้างใน Backend ภายใน Transaction เดียวกับผู้ติดต่อ

หน้าข้อมูลลูกค้า/ผู้ติดต่อแสดงแบบร่างและงาน OCR ที่รอตรวจสอบควบคู่กับส่วนอ่านนามบัตร ผู้ส่งบันทึกแบบร่าง ลบก่อนส่งตรวจ หรือส่งตรวจได้ ผู้ตรวจสอบเห็นรายการตามการตั้งค่าบริษัทและยืนยันเพื่อนำเข้าทะเบียน การตรวจสอบต้องมีสิทธิ์ `EDIT` และ `CREATE` ของเมนู และต้องเป็นผู้ตรวจสอบที่กำหนดหรืออยู่ฝ่าย/แผนกเดียวกับผู้ส่งตามระดับที่ตั้งค่า การสร้างลูกค้าใหม่ยังต้องผ่านสิทธิ์ระบบขาย `TDARCustomer.DataSource` ใช้ `0` สำหรับคีย์ปกติและ `1` สำหรับลูกค้าใหม่จาก OCR โดยไม่เปลี่ยนที่มาของลูกค้าเดิม แบบร่างและรูปเก็บใน `TDSTBusinessCardDraft` และ `TDSTBusinessCardDraftImage` และสร้างลูกค้า/ผู้ติดต่อเมื่อผู้ตรวจสอบยืนยันเท่านั้น

เมนู `55003` ข้อมูลผู้ขาย/ผู้ติดต่อใช้ ScreenType 1, RunData 0 และไม่รองรับการเลือกคอลัมน์ พิมพ์ ส่งออก หรือขออนุมัติเอกสาร ใช้ขั้นตอน OCR แบบร่างและส่งตรวจเช่นเดียวกับลูกค้า โดยใช้การตั้งค่าผู้ตรวจสอบ `SUPPLIER` และเก็บแบบร่าง รูป และผู้ติดต่อแยกใน `TDSTSupplierBusinessCardDraft`, `TDSTSupplierBusinessCardDraftImage` และ `TDAPVendorContact` เมื่อยืนยันจึงเชื่อมหรือสร้าง `TDAPVendor` ภายใน Transaction เดียวกัน ผู้ใช้ต้องมีสิทธิ์เมนู 55003 และสิทธิ์ดู/สร้างผู้ขายเมนู 08007 ตามการดำเนินการ `TDAPVendor.DataSource` ใช้ 0 สำหรับข้อมูลเดิมและ 1 สำหรับผู้ขายที่สร้างจาก OCR

> สถานะหลักฐาน ณ 13 พ.ย. 2569: แยกข้อกำหนดที่เขียนไว้แล้วออกจาก Route/โค้ดที่พบจริง; ชื่อ Route ไม่ใช่ข้อกำหนดธุรกิจ

## ขอบเขตและเจ้าของ

- ระบบธุรกิจ: ระบบส่วนกลาง
- โค้ดอาจอยู่ใน Core และหลายโมดูล; ดูแหล่งอ้างอิงรายเมนู
- ProjectCode และเจ้าของข้อมูล: ระบุเฉพาะเมื่อมีหลักฐานใน Route/เอกสาร; ต้องตรวจ migration และ API ก่อนแก้ข้อมูล

## เมนูและพฤติกรรมที่พบในโค้ด

| MenuCode | Route / หน้าที่เห็นจากชื่อ | ScreenType | ProjectCode ใน Route | โค้ด | หลักฐาน |
|---|---|---:|---|---|---|
| `01007` | `laooMenuManagement` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `01008` | `qrCodeGenerator` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `05004` | `companyDocumentNumberFormat` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `10008` | `companyAiCapabilities` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `10009` | `/company/position-levels` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `10010` | `/company/menu-data-access` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `10011` | `/company/approval-pattern` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `13001` | `companyBranches` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `13002` | `companyPersons` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `14001` | `assetLocations` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `55001` | `companyBusinessCardOcrSettings` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `55002` | `companyContacts` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `59003` | `ไม่พบ Route` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `64001` | `companyAiIntentTest` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `64002` | `companyAiSettings` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `64003` | `companyAiAgents` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `65001` | `/company/my-system/settings` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |
| `65002` | `/company/my-system/sap-pms` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |

กลุ่มเมนู `65` ภายใต้ระบบของฉันใช้ชื่อ `ระบบ-IT` โดยมีเมนู `65001` กำหนดค่าระบบ (หน้าเปล่าชั่วคราว) และ `65002` ตรวจสอบข้อมูล API SAP-PMS อยู่ภายในกลุ่มเดียวกัน เมนู `65002` เป็น ScreenType 3 และใช้เปรียบเทียบไฟล์ PMS กับ SAP ในหน่วยความจำ ดูรายละเอียดที่ [ระบบเปรียบเทียบ SAP-PMS](../../projects/sap_pms/README.md)

เมนู `65003` ประเภทAvailability เป็น ScreenType 1 ในระบบ-IT ใช้กลุ่มคงที่ Network, System และ Security แต่ละรายการมีชื่อประเภท ระดับความรุนแรง 0 ปกติ, 1 รุนแรง, 2 รุนแรงมาก และจำนวนนาทีมาตรฐานตั้งแต่ 1 นาที ข้อมูลแยกตามบริษัท ใช้สิทธิ์ VIEW, CREATE, EDIT และ DELETE ไม่กำหนดฝ่ายรับผิดชอบ ไม่รองรับรันรหัส พิมพ์ ส่งออก อนุมัติ แจ้งเตือน หรือจัดเรียงคอลัมน์

เมนู `65004` Availability & Security เป็น ScreenType 1 ในระบบ-IT เก็บรายการแยกบริษัท โดยเลือกกลุ่มและประเภทจากเมนู `65003` ระบุผู้แจ้ง รายละเอียดและหมายเหตุ สถานะเริ่ม `0` รอดำเนินการ กดเริ่มงานเป็น `1` โดยกำหนดวันที่และเวลาเริ่มงานได้ จากนั้นปิดงานเป็น `2` โดยระบุเวลาสิ้นสุดและหมายเหตุปิดงานแยก หรือยกเลิกเป็น `3` จากสถานะ 0/1 การเปลี่ยนสถานะใช้สิทธิ์ EDIT และ Backend ตรวจสถานะและบริษัทซ้ำ แสดงข้อมูลแบบ Card พร้อมเวลาที่ใช้จริงเทียบกับนาทีมาตรฐานและตัวกรองในเวลา/เกินเวลา ไม่รองรับรันรหัส พิมพ์ ส่งออก อนุมัติ ผู้รับผิดชอบ แจ้งเตือน หรือมุมมองงานระดับฝ่าย/แผนก
| `66001` | `/company/my-system/travel` | ไม่พบ | `ไม่พบ` | ไม่ระบุ | [`lib/app/router/app_menu_route_registry.dart`](../../lib/app/router/app_menu_route_registry.dart) |

## ข้อกำหนด Function ปัจจุบัน

ยังไม่พบสเปก Function ที่ยืนยันครบทุกเมนูในระบบนี้; ข้อกำหนดที่ย้ายและตรวจได้จะอยู่ในหัวข้อเฉพาะด้านล่าง

## Input / Validation / Flow / สถานะ / Permission / API

สำหรับเมนูที่ไม่มีสเปกเฉพาะ ยังไม่ยืนยันรายละเอียด Input, Validation, Flow, สถานะ, ActionCode, API และตารางข้อมูลจากการมี Route เพียงอย่างเดียว ต้องเปิด Controller, DTO, migration และสิทธิ์ของ MenuCode ก่อนพัฒนา

## ความเชื่อมโยงข้ามระบบและช่องว่าง

ดูแหล่ง Route รายเมนูและ [รายงานช่องว่าง](../reports/FUNCTION_DOC_AUDIT_20261113.md) ก่อนแก้ไขข้ามโมดูล

## สถานะรายละเอียดรายเมนู

| MenuCode | Input / Validation | Flow / สถานะ | Permission | API / DTO |
|---|---|---|---|---|
| `01007` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `01008` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `05004` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `10008` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `10009` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `10010` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `10011` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `13001` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `13002` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `14001` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `55001` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `55002` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `59003` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `64001` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `64002` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `64003` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `65001` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `65002` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `66001` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |

## เอกสารร่างที่เกี่ยวข้อง

- [หน้าสิทธิ์ระดับย่อย](../drafts/SUB_PERMISSION_SCREEN_DRAFT.md) เป็นแบบร่าง ต้องตรวจ Source และสิทธิ์ปัจจุบันก่อนใช้

## ศัพท์และกติกาจาก CONTEXT เดิม

## People Language

**Person**:
ตัวตนกลางของบุคคลหนึ่งคนภายใน Company ซึ่งอาจมีหลายบทบาทและมีบัญชีเข้าใช้งานเดียวกัน
_Avoid_: Employee, Resident, User เมื่อต้องการกล่าวถึงตัวบุคคล

**Employee**:
บทบาทการทำงานของ Person ภายใน Company ซึ่งมีข้อมูลเฉพาะงาน เช่น รหัสพนักงาน ฝ่าย แผนก และตำแหน่ง

เมนูพนักงานบริษัท `10001` บันทึกวันเกิดในข้อมูลพนักงาน และอนุญาตกรองเดือนเกิดเฉพาะผู้ได้รับสิทธิ์ระดับย่อย `CHECK_EMPLOYEE_BIRTHDAY` หรือผู้ดูแลบริษัท โดย API ตรวจสิทธิ์ก่อนกรองข้อมูล
_Avoid_: Person, User

**Employee Organization Assignment**:
ประวัติช่วงวันที่ที่ Employee สังกัด Branch ฝ่าย และแผนก เพื่อให้ทุก Project อ้างโครงสร้างองค์กรตามวันที่เกิดรายการแทนค่าปัจจุบัน
_Avoid_: สังกัดปัจจุบันบน Employee, Work Schedule Group

**Home Branch**:
Branch ที่ Employee สังกัดตาม Employee Organization Assignment ใน Work Date
_Avoid_: Work Branch, Branch ของอุปกรณ์ที่รับ Event

**Work Branch**:
Branch ที่ Employee ถูกจัดให้ปฏิบัติงานตามตารางหรือ Schedule Override ใน Work Date ซึ่งอาจต่างจาก Home Branch
_Avoid_: Home Branch, การย้ายสังกัด

**Resident**:
บทบาทการพักอาศัยของ Person ซึ่งผูกกับสถานที่พักและช่วงเวลาการเข้าพัก
_Avoid_: Employee, User, Tenant เมื่อหมายถึงผู้พักอาศัยทุกประเภท

**User**:
บัญชีที่ Person ใช้ยืนยันตัวตนและเข้าสู่ระบบ โดยหนึ่ง Person ภายใน Company มีบัญชีหลักเพียงหนึ่งบัญชี
_Avoid_: Person, Employee, Resident

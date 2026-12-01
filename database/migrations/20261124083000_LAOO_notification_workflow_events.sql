SET NOCOUNT ON;
SET XACT_ABORT ON;

/* One menu-level policy can now cover the complete workflow. The event rows
   remain internal routing metadata and are no longer separate UI settings. */
DECLARE @events TABLE(MenuCode nvarchar(50), EventCode nvarchar(80), EventName nvarchar(200), SupportsRealtime bit, SupportsScheduled bit);
INSERT INTO @events VALUES
(N'69002',N'APPROVAL_REQUESTED',N'ส่งขออนุมัติ',1,0),
(N'69002',N'APPROVED',N'อนุมัติแล้ว',1,0),
(N'69002',N'RETURNED',N'ตีกลับ',1,0),
(N'69002',N'HOLD',N'Hold',1,0),
(N'69002',N'CANCELLED',N'ยกเลิก',1,0),
(N'69002',N'REJECTED',N'ไม่อนุมัติ',1,0),
(N'69002',N'HOLD_RELEASED',N'ปลด Hold / ดำเนินการต่อ',1,0),
(N'66001',N'APPROVAL_REQUESTED',N'ส่งขออนุมัติ',1,0),
(N'66001',N'APPROVED',N'อนุมัติแล้ว',1,0),
(N'66001',N'RETURNED',N'ตีกลับ',1,0),
(N'66001',N'HOLD',N'Hold',1,0),
(N'66001',N'CANCELLED',N'ยกเลิก',1,0),
(N'66001',N'REJECTED',N'ไม่อนุมัติ',1,0),
(N'66001',N'HOLD_RELEASED',N'ปลด Hold / ดำเนินการต่อ',1,0);

INSERT dbo.TDSTNotificationEvent(MenuCode,EventCode,EventName,SupportsRealtime,SupportsScheduled,IsActive,AvailableFree)
SELECT E.MenuCode,E.EventCode,E.EventName,E.SupportsRealtime,E.SupportsScheduled,1,0
FROM @events E
WHERE EXISTS (SELECT 1 FROM dbo.TDADMainMenu M WHERE M.MenuCode=E.MenuCode AND M.IsActive=1)
  AND NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationEvent X WHERE X.MenuCode=E.MenuCode AND X.EventCode=E.EventCode);

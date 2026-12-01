SET XACT_ABORT ON;
BEGIN TRANSACTION;

IF NOT EXISTS (SELECT 1 FROM dbo.TDADMainMenu WHERE MenuCode=N'69002' AND IsActive=1 AND IsVisible=1)
    THROW 54470,N'Purchase request menu 69002 is unavailable.',1;

IF OBJECT_ID(N'dbo.TDSTCompanyNotificationRecipient',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDSTCompanyNotificationRecipient
    (
        CompanyID bigint NOT NULL,
        MenuCode nvarchar(50) NOT NULL,
        EventCode nvarchar(80) NOT NULL,
        RecipientType varchar(12) NOT NULL,
        TargetID bigint NOT NULL,
        CreateBy bigint NOT NULL,
        CreateDate datetime2 NOT NULL CONSTRAINT DF_TDSTCompanyNotificationRecipient_CreateDate DEFAULT SYSUTCDATETIME(),
        CONSTRAINT PK_TDSTCompanyNotificationRecipient PRIMARY KEY (CompanyID,MenuCode,EventCode,RecipientType,TargetID),
        CONSTRAINT CK_TDSTCompanyNotificationRecipient_Type CHECK (RecipientType IN ('DIVISION','DEPARTMENT','EMPLOYEE')),
        CONSTRAINT FK_TDSTCompanyNotificationRecipient_Event FOREIGN KEY (MenuCode,EventCode)
            REFERENCES dbo.TDSTNotificationEvent(MenuCode,EventCode)
    );
    CREATE INDEX IX_TDSTCompanyNotificationRecipient_Event
        ON dbo.TDSTCompanyNotificationRecipient(CompanyID,MenuCode,EventCode);
END;

UPDATE dbo.TDADMainMenu SET SendToNotificationSystem=1 WHERE MenuCode=N'69002';

IF NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'69002' AND EventCode=N'APPROVAL_REQUESTED')
    INSERT dbo.TDSTNotificationEvent(MenuCode,EventCode,EventName,SupportsRealtime,SupportsScheduled,IsActive,AvailableFree)
    VALUES(N'69002',N'APPROVAL_REQUESTED',N'ใบแจ้งความต้องการสินค้าส่งขออนุมัติ',1,0,1,0);

IF NOT EXISTS (SELECT 1 FROM dbo.TDSTNotificationEvent WHERE MenuCode=N'69002' AND EventCode=N'APPROVED')
    INSERT dbo.TDSTNotificationEvent(MenuCode,EventCode,EventName,SupportsRealtime,SupportsScheduled,IsActive,AvailableFree)
    VALUES(N'69002',N'APPROVED',N'ใบแจ้งความต้องการสินค้าอนุมัติแล้ว',1,0,1,0);

COMMIT TRANSACTION;

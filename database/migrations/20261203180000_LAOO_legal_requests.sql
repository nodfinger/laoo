CREATE TABLE dbo.TDSTLegalRequest (
 Id bigint IDENTITY PRIMARY KEY, CompanyID bigint NOT NULL, UserID bigint NOT NULL,
 RequestKey uniqueidentifier NOT NULL, RequestNo nvarchar(30) NOT NULL,
 RequestDate date NOT NULL, NeededDate date NULL, Purpose nvarchar(2000) NOT NULL,
 Stamp nvarchar(2000) NOT NULL, Remark nvarchar(2000) NOT NULL,
 Status varchar(12) NOT NULL CHECK(Status IN ('DRAFT','PENDING','APPROVED','REJECTED')),
 UNIQUE(CompanyID,RequestNo), UNIQUE(CompanyID,UserID,RequestKey)
);
CREATE TABLE dbo.TDSTLegalRequestLine (
 RequestID bigint NOT NULL REFERENCES dbo.TDSTLegalRequest(Id), ItemID bigint NOT NULL,
 DocumentName nvarchar(250) NOT NULL, Quantity int NOT NULL CHECK(Quantity>0),
 Remark nvarchar(2000) NOT NULL, PRIMARY KEY(RequestID,ItemID)
);
CREATE TABLE dbo.TDSTLegalRequestStep (
 RequestID bigint NOT NULL REFERENCES dbo.TDSTLegalRequest(Id), StepNo int NOT NULL,
 Slot nvarchar(80) NOT NULL, EmployeeID bigint NOT NULL, AnySlot bit NOT NULL,
 DecidedBy bigint NULL, DecidedAt datetime2 NULL, PRIMARY KEY(RequestID,StepNo,Slot,EmployeeID)
);
CREATE INDEX IX_LegalRequestLine_History ON dbo.TDSTLegalRequestLine(ItemID,RequestID);

CREATE OR ALTER PROCEDURE dbo.TMTimestampCorrectionEvents
    @CompanyID bigint, @RequestID bigint
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @events TABLE (
        SourceID nvarchar(100) PRIMARY KEY, EmployeeID bigint, EventTime datetime2(3),
        ActorID bigint, Submitted datetime2(3), Fingerprint varbinary(32)
    );
    INSERT @events
    SELECT K.SourceID,D.SubjectEmployeeID,D.RequestedDateTime,R.ActorUserID,R.SubmittedDate,H.Fingerprint
    FROM dbo.TDTMRequest R
    JOIN dbo.TDTMTimeCorrectionDetail D ON D.RequestID=R.RequestID AND D.CompanyID=R.CompanyID
    CROSS APPLY (VALUES(CONCAT(N'TIME_CORRECTION:',R.RequestID,N':',D.TimeCorrectionDetailID))) K(SourceID)
    CROSS APPLY (VALUES(HASHBYTES('SHA2_256',CONCAT(R.CompanyID,N':',K.SourceID)))) H(Fingerprint)
    WHERE R.CompanyID=@CompanyID AND R.RequestID=@RequestID AND R.ProcessCode='TIME_CORRECTION'
      AND NOT EXISTS (SELECT 1 FROM dbo.TDTMAttendanceEvent A WITH (UPDLOCK,HOLDLOCK)
                      WHERE A.CompanyID=R.CompanyID AND A.EventFingerprint=H.Fingerprint);

    INSERT dbo.TDTMAttendanceImportBatch(CompanyID,SourceCode,IdempotencyKey,EventCount,AcceptedCount,SkippedCount,CreateBy,CreateDate)
    SELECT @CompanyID,'TIME_CORRECTION',SourceID,1,1,0,ActorID,Submitted FROM @events;
    INSERT dbo.TDTMAttendanceEvent(AttendanceImportBatchID,CompanyID,EmployeeID,SourceCode,SourceEventID,
        DeviceCode,EventDateTime,PayloadHash,EventFingerprint,CreateBy,CreateDate)
    SELECT B.AttendanceImportBatchID,@CompanyID,X.EmployeeID,'TIME_CORRECTION',X.SourceID,N'',X.EventTime,
           HASHBYTES('SHA2_256',CONVERT(nvarchar(33),X.EventTime,126)),X.Fingerprint,X.ActorID,X.Submitted
    FROM @events X JOIN dbo.TDTMAttendanceImportBatch B ON B.CompanyID=@CompanyID AND B.IdempotencyKey=X.SourceID;
END;
GO
CREATE OR ALTER VIEW dbo.VWTMAttendanceEventStatus AS
SELECT A.*,R.StatusCode AS CorrectionStatus,
       CAST(CASE WHEN A.SourceCode<>'TIME_CORRECTION' OR R.StatusCode='APPROVED' THEN 1 ELSE 0 END AS bit) AS IsEffective
FROM dbo.TDTMAttendanceEvent A
LEFT JOIN dbo.TDTMTimeCorrectionDetail D ON A.SourceCode='TIME_CORRECTION' AND A.CompanyID=D.CompanyID
    AND D.TimeCorrectionDetailID=TRY_CONVERT(bigint,PARSENAME(REPLACE(A.SourceEventID,':','.'),1))
    AND A.SourceEventID=CONCAT(N'TIME_CORRECTION:',D.RequestID,N':',D.TimeCorrectionDetailID)
    AND D.SubjectEmployeeID=A.EmployeeID
LEFT JOIN dbo.TDTMRequest R ON R.CompanyID=D.CompanyID AND R.RequestID=D.RequestID AND R.ProcessCode='TIME_CORRECTION';
GO
DECLARE @company bigint,@request bigint;
DECLARE requests CURSOR LOCAL FAST_FORWARD FOR
    SELECT CompanyID,RequestID FROM dbo.TDTMRequest WHERE ProcessCode='TIME_CORRECTION' AND StatusCode='PENDING';
OPEN requests;
FETCH NEXT FROM requests INTO @company,@request;
WHILE @@FETCH_STATUS=0
BEGIN
    EXEC dbo.TMTimestampCorrectionEvents @company,@request;
    FETCH NEXT FROM requests INTO @company,@request;
END;
CLOSE requests;
DEALLOCATE requests;

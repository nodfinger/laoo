UPDATE M SET MenuName=N'ตารางพนักงานรายบุคคล'
FROM dbo.TDADMainMenu M
WHERE M.MenuCode='27004' AND M.ScreenType=1
  AND M.RoutePath='/company/time-employee-schedules'
  AND EXISTS (SELECT 1 FROM dbo.TDADProjectMenu PM
              JOIN dbo.TDADProject P ON P.ProjectID=PM.ProjectID
              WHERE PM.MenuCode=M.MenuCode AND P.ProjectCode=N'LAOO_TIME');
IF @@ROWCOUNT <> 1 THROW 52410,N'ไม่พบเมนูตารางพนักงานรายบุคคลของระบบ Time',1;

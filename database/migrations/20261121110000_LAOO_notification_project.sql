SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF NOT EXISTS(SELECT 1 FROM dbo.TDADProject WHERE ProjectCode=N'LAOO_NOTIFICATION')
 INSERT dbo.TDADProject(ProjectCode,ProjectNameTH,ProjectNameEN,DescriptionText,ProjectType,SortOrder,IconName,IsExpandedDefault,IsActive)
 VALUES(N'LAOO_NOTIFICATION',N'ระบบแจ้งเตือน',N'Notification system',N'จัดการเหตุการณ์และการแจ้งเตือน',N'BUSINESS',710,N'notifications',0,1);
IF NOT EXISTS(SELECT 1 FROM dbo.TDADFeature WHERE FeatureCode=N'NOTIFICATION_SYSTEM')
 INSERT dbo.TDADFeature(FeatureCode,FeatureName,FeatureDescription,IsActive,SortOrder)
 VALUES(N'NOTIFICATION_SYSTEM',N'ระบบแจ้งเตือน',N'ตั้งค่าและรับแจ้งเตือนตามแพ็กเกจ',1,710);
COMMIT;

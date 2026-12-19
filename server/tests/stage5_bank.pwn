stock QStage5Bank() {
    new account=gA[1][aID],other=gA[0][aID],base1=qCash[1],base0=qCash[0],bank1=gA[1][aBank],bank0=gA[0][aBank],query[350],order,dialog;
    BV_SQL("UPDATE accounts SET cash=5000,bank=1000 WHERE id=2");BV5_SyncCash(account);
    gSpawned[0]=true;gSpawned[1]=true;gA[0][aHealth]=100.0;gA[1][aHealth]=100.0;
    BVQuest_Command(1,"/quests");
    Check(strfind(qDialogTitle[1],"2/3")>=0,"journal updates to two completed objectives");
    BVQuest_Reply(1,gQuestDialog[1],1,0);
    Check(gDonateAction[1]==10 && gDonateTarget[1]==1 && gBankOrder[1]==0 && qCash[1]==5000 && BVQuest_Stage(account)==3,
        "quest opens own deposit amount input with no order, debit or progress");

    Check(!BVBank_Request(1,1,0) && !BVBank_Request(1,1,1000001) && !BVBank_Request(1,3,100,1),"bank rejects invalid amounts and self transfers");
    Check(BVBank_Command(1,"/deposit 1000") && gBankOrder[1]>0 && qCash[1]==5000 && gA[1][aBank]==1000 && BVQuest_Stage(account)==3,"deposit proposal never moves funds or completes the quest before confirmation");
    order=gBankOrder[1];dialog=gDonateDialog[1];
    BV_SQL("CREATE TEMP TRIGGER qa_quest_bank_audit BEFORE INSERT ON audit WHEN NEW.kind='bank_operation' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVBank_Apply(1,order) && BVQuest_Stage(account)==3 && qCash[1]==5000,"failed bank write cannot advance the quest");
    BV_SQL("DROP TRIGGER qa_quest_bank_audit");
    BV5_Dialog(1,dialog,1,0);
    Check(BVQuest_Stage(account)==4,"confirmed real deposit advances the final objective");
    Check(qCash[1]==4000 && gA[1][aBank]==2000 && !BVBank_Apply(1,order),"deposit commits both balances once and updates live account cache");
    Check(!BV5_Dialog(1,dialog,1,0) && qCash[1]==4000,"deposit dialog replay cannot debit again");
    new walletLog=Scalar("SELECT count(*) AS value FROM bank_ledger"),walletOrder=gBankOrder[1];
    Check(BVStage_Command(1,"/wallet")==1 && qDialog[1]==gStageDialog[1] && strfind(qDialogBody[1],"Наличные: 4000 руб.")>=0 &&
        strfind(qDialogBody[1],"Банк: 2000 руб.")>=0 && strfind(qDialogBody[1],"/bank ")>=0 && strfind(qDialogBody[1],"/bankhistory")>=0,
        "wallet command shows committed cash and bank totals with current bank actions");
    Check(qCash[1]==4000 && gA[1][aBank]==2000 && gBankOrder[1]==walletOrder && Scalar("SELECT count(*) AS value FROM bank_ledger")==walletLog,
        "wallet opens a read-only dialog without modifying balances or bank order");
    Check(BVBank_Request(1,2,1000) && BVBank_Apply(1,gBankOrder[1]) && qCash[1]==5000 && gA[1][aBank]==1000,"withdrawal conserves total cash plus bank");
    BVBank_Request(1,2,1001);Check(!BVBank_Apply(1,gBankOrder[1]) && qCash[1]==5000 && gA[1][aBank]==1000,"withdrawal cannot overdraw canonical bank balance");BVBank_Cancel(1);
    BVBank_Request(1,1,5001);Check(!BVBank_Apply(1,gBankOrder[1]) && qCash[1]==5000,"deposit cannot mint bank funds without cash");BVBank_Cancel(1);
    BVBank_Request(1,1,10);dialog=gDonateDialog[1];BV5_Dialog(1,dialog,0,0);Check(!BVBank_Apply(1,gBankOrder[1]) && qCash[1]==5000,"cancelled bank proposal never executes");
    BVBank_Request(1,1,10);order=gBankOrder[1];format(query,sizeof query,"UPDATE bank_orders SET created_at=%d WHERE id=%d",gettime()-61,order);BV_SQL(query);
    Check(!BVBank_Apply(1,order) && qCash[1]==5000,"expired banking confirmation cannot execute");BVBank_Cancel(1);
    BVBank_Request(1,1,10);order=gBankOrder[1];gA[1][aSession]++;Check(!BVBank_Apply(1,order),"banking draft is bound to authenticated account session");gA[1][aSession]--;BVBank_Cancel(1);
    BVBank_Request(1,1,100);order=gBankOrder[1];
    BV_SQL("CREATE TEMP TRIGGER qa_bank_fail BEFORE INSERT ON audit WHEN NEW.kind='bank_operation' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    Check(!BVBank_Apply(1,order) && qCash[1]==5000 && gA[1][aBank]==1000,"real audit failure rolls back cash and bank together");BV_SQL("DROP TRIGGER qa_bank_fail");BVBank_Cancel(1);
    BVBank_Request(1,3,250,0);order=gBankOrder[1];gA[0][aID]=999999;
    Check(BVBank_Apply(1,order) && gA[1][aBank]==750,"confirmed bank transfer follows original stable recipient account after disconnect");
    gA[0][aID]=other;BV5_SyncCash(other);Check(gA[0][aBank]==bank0+250 && qCash[0]==base0,"bank transfer credits only recipient bank and does not create cash");
    BV_SQL("UPDATE accounts SET bank=2000000000 WHERE id=1");BV5_SyncCash(other);BVBank_Request(1,3,1,0);
    Check(!BVBank_Apply(1,gBankOrder[1]) && gA[1][aBank]==750,"recipient bank cap rolls back sender debit");BVBank_Cancel(1);
    format(query,sizeof query,"UPDATE accounts SET bank=%d WHERE id=%d",bank0+250,other);BV_SQL(query);BV5_SyncCash(other);
    QJobPlace(0,1);QJobPlace(1,8);Check(!BVBank_Request(1,4,100,0),"cash handover requires nearby recipient");
    QJobPlace(0,4);QJobPlace(1,4);Check(!BVBank_Request(1,4,100001,0),"cash handover enforces own 100k limit");
    Check(BVBank_Request(1,4,200,0),"nearby cash handover can be proposed");order=gBankOrder[1];QJobPlace(0,1);
    Check(!BVBank_Apply(1,order) && qCash[1]==5000 && qCash[0]==base0,"recipient departure cancels cash handover without debit");BVBank_Cancel(1);
    QJobPlace(0,4);qWorld[0]=99;Check(!BVBank_Request(1,4,200,0),"cash cannot cross virtual worlds");qWorld[0]=0;
    BVBank_Request(1,4,200,0);order=gBankOrder[1];Check(BVBank_Apply(1,order) && qCash[1]==4800 && qCash[0]==base0+200,"cash handover conserves both wallets and updates both HUDs");
    Check(!BVBank_Apply(1,order),"cash handover replay cannot duplicate recipient cash");
    BVAuth_Save(1);Check(Scalar("SELECT bank AS value FROM accounts WHERE id=2")==750 && Scalar("SELECT cash AS value FROM accounts WHERE id=2")==4800,"character autosave cannot overwrite committed financial transactions");
    BVBank_Menu(1);dialog=gDonateDialog[1];BV5_Dialog(1,dialog,1,0);dialog=gDonateDialog[1];BV5_Dialog(1,dialog,1,0,"50");
    Check(gBankOrder[1]>0 && qCash[1]==4800,"existing server-dialog bank input prepares confirmation without immediate spend");BVBank_Cancel(1);
    Check(!BVLicense_Has(account) && !BVLicense_Issue(1),"driver privilege is absent until full server exam completes");
    BVLicense_Menu(1);BV5_Dialog(1,gDonateDialog[1],1,0);BV5_Dialog(1,gDonateDialog[1],1,1);
    Check(!gLicenseUntil[1] && !BVLicense_Has(account) && qCash[1]==4800,"wrong driving answer ends exam without fee");
    BVLicense_Menu(1);BV5_Dialog(1,gDonateDialog[1],1,0);Check(!gLicenseUntil[1],"failed test has a server enforced retry pause");gLicenseRetry[1]=0;
    BVLicense_Menu(1);BV5_Dialog(1,gDonateDialog[1],1,0);gLicenseUntil[1]=gettime()-1;BV5_Dialog(1,gDonateDialog[1],1,0);
    Check(!BVLicense_Has(account) && !gLicenseUntil[1],"expired exam cannot issue document");
    BVLicense_Menu(1);BV5_Dialog(1,gDonateDialog[1],1,0);dialog=gDonateDialog[1];BV5_Dialog(1,dialog,1,0);
    Check(gLicenseStep[1]==1 && !BV5_Dialog(1,dialog,1,0),"exam advances in order and rejects old answer dialog replay");
    new const answers[]={1,2,0,1};
    BV_SQL("CREATE TEMP TRIGGER qa_license_fail BEFORE INSERT ON audit WHEN NEW.kind='license_issued' BEGIN SELECT RAISE(ABORT,'fixture'); END");
    for(new k=0;k<sizeof answers;k++)BV5_Dialog(1,gDonateDialog[1],1,answers[k]);
    Check(!BVLicense_Has(account) && qCash[1]==4800,"failed license persistence rolls back fee and document atomically");BV_SQL("DROP TRIGGER qa_license_fail");
    BVLicense_Menu(1);BV5_Dialog(1,gDonateDialog[1],1,0);BV5_Dialog(1,gDonateDialog[1],1,0);
    for(new k=0;k<sizeof answers;k++)BV5_Dialog(1,gDonateDialog[1],1,answers[k]);
    Check(BVLicense_Has(account) && qCash[1]==4300,"correct complete exam charges exactly 500 and persists license");
    Check(!BVLicense_Issue(1) && qCash[1]==4300,"license completion replay never charges or issues twice");
    BVDocs_Show(1,0);Check(qDialog[0]>=4600 && qDialog[0]<5000,"passport presentation uses existing native server dialog renderer");
    // Retain document and logs for actual restart, restore old financial fixtures.
    format(query,sizeof query,"UPDATE accounts SET cash=%d,bank=%d WHERE id=%d",base1,bank1,account);BV_SQL(query);BV5_SyncCash(account);
    format(query,sizeof query,"UPDATE accounts SET cash=%d,bank=%d WHERE id=%d",base0,bank0,other);BV_SQL(query);BV5_SyncCash(other);
    qPos[0][0]=9.5;qPos[0][1]=33.5;qPos[0][2]=8.5;qHealth[0]=80.0;qArmour[0]=20.0;qSkin[0]=7;
    return 1;
}

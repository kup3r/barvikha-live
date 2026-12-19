// Two synthetic game SIMs. No OS contacts or external service.
stock QContacts_At(playerid,dialog,response,row,const input[]=""){
    new text[100];format(text,sizeof text,"%s",input);
    return OnDialogResponse(playerid,dialog,response,row,text);
}
stock QContacts_Respond(playerid,row,const input[]=""){
    return QContacts_At(playerid,qDialog[playerid],1,row,input);
}
stock QContacts(first,second){
    new number[7],label[BV_CONTACT_LABEL],target,id,dialog,query[180],balance;
    BVPhone_Command(0,"/phone");
    Check(strfind(qDialogBody[0],"Контакты")>=0,"phone offers address book without shifting old actions");
    QContacts_Respond(0,11);
    Check(gContactUI[0][ctStage]==ctList && strfind(qDialogTitle[0],"0/12")>=0,"phone contacts opens private empty book");
    QContacts_Respond(0,0);QContacts_Respond(0,-1,"00123");
    Check(gContactUI[0][ctStage]==ctNumber,"own SIM cannot become a contact");
    QContacts_Respond(0,-1,"99999");Check(gContactUI[0][ctStage]==ctNumber,"unknown game SIM not saved");
    QContacts_Respond(0,-1,"000456");Check(gContactUI[0][ctStage]==ctName,"valid chosen number preserves leading zeros");
    QContacts_Respond(0,-1,"{FF0000}Имя");
    Check(gContactUI[0][ctStage]==ctName && Scalar("SELECT COUNT(*) AS value FROM rp_phone_contacts")==0,"label rejects markup and reopens input without writing");
    dialog=qDialog[0];QContacts_Respond(0,-1,"Ёж-2");QContacts_At(0,dialog,1,-1,"Replay");
    Check(strfind(qDialogBody[0],"Ёж-2 · 000456")>=0 && gContactUI[0][ctRowCount]==1,"CP1251 label and six digits appear once after replay");
    id=gContactRows[0][0];
    Check(BVContacts_Read(first,id,target,number,sizeof number,label,sizeof label) && target==second && !strcmp(number,"000456") && !strcmp(label,"Ёж-2"),"persisted entry retains exact private alias and target");
    Check(!BVContacts_Read(second,id,target,number,sizeof number,label,sizeof label) && !BVContacts_Remove(1,id),"different owner cannot read or delete by contact id");
    Check(!BVContacts_Add(0,second,"000456","Дубликат") && !BVContacts_Add(0,first,"000456","Подмена"),"duplicate or mismatched identity cannot be inserted");
    BVPhone_Command(1,"/phone contacts");Check(!gContactUI[1][ctRowCount] && strfind(qDialogBody[1],"Ёж-2")==-1,"other player's address book is empty");
    gPhoneNextRing[0]=0;QContacts_Respond(0,1);QContacts_Respond(0,0);
    Check(gPhoneCall[0][pcPhase]==BV_PHONE_DIALING && gPhoneCall[1][pcPhase]==BV_PHONE_RINGING && BVPhone_Active(0,number,sizeof number,balance) && balance==100,"dial from saved contact uses existing ring; no charge until answer");
    BVPhone_End(0,false);gPhoneNextRing[0]=0;
    BVPhone_Command(0,"/phone contacts");QContacts_Respond(0,1);QContacts_Respond(0,1);
    dialog=qDialog[0];QContacts_At(0,dialog,0,-1,"");QContacts_At(0,dialog,1,-1,"");
    Check(BVContacts_Read(first,id,target,number,sizeof number,label,sizeof label),"cancelled deletion and replay do not delete");
    QContacts_Respond(0,1);dialog=qDialog[0];gContactUI[0][ctUntil]=gettime();QContacts_At(0,dialog,1,-1,"");
    Check(BVContacts_Read(first,id,target,number,sizeof number,label,sizeof label),"expired confirmation is inert");
    BVPhone_Command(0,"/phone contacts");QContacts_Respond(0,1);QContacts_Respond(0,1);dialog=qDialog[0];gAuthEpoch[0]++;
    QContacts_At(0,dialog,1,-1,"");Check(BVContacts_Read(first,id,target,number,sizeof number,label,sizeof label),"new login rejects the previous delete intent");
    BVPhone_Command(0,"/phone contacts");QContacts_Respond(0,1);QContacts_Respond(0,1);dialog=qDialog[0];
    Check(BVContacts_Remove(0,id) && BVContacts_Add(0,second,"000456","Новый"),"replace fixture contact while prompt is open");
    QContacts_At(0,dialog,1,-1,"");Check(gContactRows[0][0]>id && strfind(qDialogBody[0],"Новый")>=0,"stale row does not delete a replacement");
    QContacts_Respond(0,1);QContacts_Respond(0,1);QContacts_Respond(0,-1);
    Check(Scalar("SELECT COUNT(*) AS value FROM rp_phone_contacts")==0,"confirmed deletion affects only the selected row");
    // Extra synthetic numeric rows fill a single owner's book; no other player state or SIM is modified.
    for(new i=0;i<BV_CONTACT_CAP;i++){
        format(query,sizeof query,"INSERT INTO rp_phone_contacts(owner,peer,number,label_hex) VALUES(%d,%d,'%d','78')",first,second,81200+i);BV_SQL(query);
    }
    BVPhone_Command(0,"/phone contacts");
    Check(gContactUI[0][ctRowCount]==BV_CONTACT_CAP && !BVContacts_Add(0,second,"000456","Лимит"),"full book lists all 12 rows and refuses further saves");
    format(query,sizeof query,"DELETE FROM rp_phone_contacts WHERE owner=%d AND number BETWEEN '81200' AND '81211'",first);BV_SQL(query);
    Check(BVContacts_Add(0,second,"000456","Ёж-2"),"one contact retained for actual process restart");
}

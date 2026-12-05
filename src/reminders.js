import * as N from 'expo-notifications';
import {Platform} from 'react-native';
import {reminderDates} from './license.mjs';
const channel='cf-renewal';
N.setNotificationHandler({handleNotification:async()=>({shouldShowBanner:true,shouldShowList:true,shouldPlaySound:false,shouldSetBadge:false})});
export async function clearReminders(){for(const n of await N.getAllScheduledNotificationsAsync())if(n.content.data?.kind==='cf-renewal')await N.cancelScheduledNotificationAsync(n.identifier);}
export async function scheduleReminders(lease,ask=false){if(Platform.OS==='android')await N.setNotificationChannelAsync(channel,{name:'Renovação CalaFone',importance:N.AndroidImportance.LOW,sound:null,vibrationPattern:[0]});let p=await N.getPermissionsAsync();if(!p.granted&&ask)p=await N.requestPermissionsAsync();if(!p.granted)return false;await clearReminders();for(const {date,days} of reminderDates(lease))await N.scheduleNotificationAsync({content:{title:'CalaFone • Renovação',body:`Seu acesso vence em ${days} dia(s).`,sound:false,data:{kind:'cf-renewal'}},trigger:{type:N.SchedulableTriggerInputTypes.DATE,date,channelId:channel}});return true;}

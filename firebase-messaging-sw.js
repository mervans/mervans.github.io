// Этот файл нужно поместить в web/firebase-messaging-sw.js.
importScripts('https://www.gstatic.com/firebasejs/13.5.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.5.1/firebase-messaging-compat.js');

firebase.initializeApp({
  // Скопируйте apiKey из секции web в lib/firebase_options.dart.
  apiKey: 'ВСТАВЬ_API_KEY',
  appId: '1:524863114022:web:4d588b37433f6c709ccfe7',
  messagingSenderId: '524863114022',
  projectId: 'mervans-project',
  authDomain: 'mervans-project.firebaseapp.com',
});

// Firebase автоматически показывает notification-сообщения в фоне.
const messaging = firebase.messaging();

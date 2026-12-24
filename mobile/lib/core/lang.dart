import 'prefs.dart';

/// Translate a piece of app text. The English text itself is the key, so anything
/// without a translation simply stays in English. Never use it on what users typed.
String tr(String en) => Prefs.lang == 'hi' ? (_hi[en] ?? en) : en;

const _hi = <String, String>{
  // Intro
  'Skip': 'छोड़ें', 'Next': 'आगे', "Let's go": 'शुरू करें', 'How LinkUp works': 'LinkUp कैसे काम करता है',
  'Plan it.': 'प्लान करो.', 'Split it.': 'बाँट लो.', 'Dump it.': 'यादें डालो.',
  'Vote on the day. No more 200 messages to pick a Saturday.': 'दिन पर वोट करो। शनिवार चुनने के लिए 200 मैसेज नहीं।',
  'Add the bill once. Everyone sees their share and pays by UPI.': 'बिल एक बार डालो। सब अपना हिस्सा देखें और UPI से दें।',
  "Everyone's photos and videos from the day, in one place.": 'उस दिन की सबकी फ़ोटो और वीडियो, एक ही जगह।',
  'Add the bill once. LinkUp works out who owes what.': 'बिल एक बार डालो। किसे कितना देना है, LinkUp बता देगा।',
  // Everyday buttons
  'Cancel': 'रद्द करें', 'Yes': 'हाँ', 'Save': 'सेव करें', 'Copy': 'कॉपी', 'Share': 'शेयर करें', 'Delete': 'हटाएँ', 'Back': 'वापस',
  'Search': 'खोजें', 'Settings': 'सेटिंग्स', 'Reply': 'जवाब दें', 'Pay': 'भुगतान करें', 'Leave': 'छोड़ें', 'Continue': 'आगे बढ़ें',
  'Try again': 'फिर कोशिश करें', 'Done': 'हो गया', 'Send': 'भेजें', 'Saved ✓': 'सेव हो गया ✓', 'Code copied': 'कोड कॉपी हो गया',
  // Login
  'Try the demo': 'डेमो देखें', 'No account needed. Sample friends, only on this phone.': 'अकाउंट की ज़रूरत नहीं। नकली दोस्त, सिर्फ़ इसी फ़ोन पर।',
  'Welcome back 👋': 'वापसी पर स्वागत है 👋', 'Make your account': 'अपना अकाउंट बनाएँ', 'Log in': 'लॉग इन करें', 'Log out': 'लॉग आउट',
  'Create account': 'अकाउंट बनाएँ', 'I already have an account': 'मेरा अकाउंट पहले से है', 'New here? Create an account': 'नए हैं? अकाउंट बनाएँ',
  'Email or username': 'ईमेल या यूज़रनेम', 'Email': 'ईमेल', 'Username': 'यूज़रनेम', 'Your name': 'आपका नाम', 'Name': 'नाम', 'Password': 'पासवर्ड',
  'Password (8+ characters)': 'पासवर्ड (कम से कम 8 अक्षर)', 'letters, numbers, . and _': 'अक्षर, अंक, . और _',
  "I'm 18 or older and agree to the Terms & Privacy Policy": 'मेरी उम्र 18 या उससे ज़्यादा है और मैं शर्तें व प्राइवेसी पॉलिसी मानता/मानती हूँ',
  'plan it. split it. dump it.': 'प्लान करो. बाँटो. यादें सहेजो.', '6-digit code': '6 अंकों का कोड',
  'Open your authenticator app, or use a recovery code': 'अपना ऑथेंटिकेटर ऐप खोलें, या रिकवरी कोड डालें',
  // Home and menu
  'Home': 'होम', 'Squads': 'स्क्वाड', 'Me': 'मैं', 'My squads': 'मेरे स्क्वाड', 'Find friends': 'दोस्त खोजें', 'Notifications': 'सूचनाएँ',
  'Your story': 'आपकी स्टोरी', 'New post': 'नई पोस्ट', 'New plan': 'नया प्लान', 'New squad': 'नया स्क्वाड', 'Join a squad': 'स्क्वाड से जुड़ें',
  'Share photos with followers': 'फ़ॉलोअर्स के साथ फ़ोटो शेयर करें', 'Poll, RSVP, checklist': 'पोल, कौन आएगा, चेकलिस्ट',
  'Start a friend group': 'दोस्तों का ग्रुप बनाएँ', 'Got a code from a friend?': 'दोस्त से कोड मिला?', 'Your feed is empty': 'आपकी फ़ीड खाली है',
  'Follow friends to see their posts here, or share your first photo.': 'दोस्तों को फ़ॉलो करें, या अपनी पहली फ़ोटो शेयर करें।',
  'Share a photo': 'फ़ोटो शेयर करें', 'People in your squads': 'आपके स्क्वाड के लोग', 'Hmm, no connection': 'कनेक्शन नहीं है',
  'All quiet': 'सब शांत है', 'Likes, plans, money and messages will show up here.': 'लाइक, प्लान, पैसे और मैसेज यहाँ दिखेंगे।',
  'Find places': 'जगहें खोजें', 'On this day': 'आज ही के दिन', "Offline: showing what's saved": 'ऑफ़लाइन: सेव की हुई जानकारी दिख रही है',
  // Posts
  'Post': 'पोस्ट', 'Comments': 'कमेंट', 'Comment…': 'कमेंट…', 'Add a comment…': 'कमेंट लिखें…', 'Delete post': 'पोस्ट हटाएँ',
  'No comments yet. Say something nice ✨': 'अभी कोई कमेंट नहीं। कुछ अच्छा लिखें ✨', 'No posts yet': 'अभी कोई पोस्ट नहीं',
  'Write a caption… (tag friends with @username)': 'कैप्शन लिखें… (@username से दोस्तों को टैग करें)', 'Add photos': 'फ़ोटो जोड़ें',
  'Add at least one photo': 'कम से कम एक फ़ोटो जोड़ें', 'hold for video': 'वीडियो के लिए दबाए रखें', 'follows you': 'आपको फ़ॉलो करते हैं',
  'Search people': 'लोग खोजें', 'Nobody here yet': 'यहाँ अभी कोई नहीं',
  // Squads and chat
  'Chat': 'चैट', 'Plans': 'प्लान', 'Money': 'पैसे', 'Fun': 'मस्ती', 'Members': 'सदस्य', 'Invite friends': 'दोस्तों को बुलाएँ',
  'Mute notifications': 'सूचनाएँ बंद करें', 'Rename squad': 'स्क्वाड का नाम बदलें', 'New invite code': 'नया इनवाइट कोड', 'Leave squad': 'स्क्वाड छोड़ें',
  'Make admin': 'एडमिन बनाएँ', 'Remove from squad': 'स्क्वाड से हटाएँ', 'Squad colour': 'स्क्वाड का रंग',
  'Friends tap + → Join a squad, then type this code': 'दोस्त + → स्क्वाड से जुड़ें दबाएँ, फिर यह कोड डालें',
  'No squads yet': 'अभी कोई स्क्वाड नहीं', 'Create a squad': 'स्क्वाड बनाएँ', 'Say hi 👋': 'हाय बोलें 👋', 'Message the squad…': 'स्क्वाड को मैसेज करें…',
  'Messages here go to everyone in the squad. Tag someone with @username.': 'यहाँ के मैसेज पूरे स्क्वाड को दिखते हैं। @username से किसी को टैग करें।',
  'Unsend': 'मैसेज वापस लें', 'Pin for everyone': 'सबके लिए पिन करें', 'Unpin': 'अनपिन करें', 'Report': 'रिपोर्ट करें',
  // Plans
  'No plans yet': 'अभी कोई प्लान नहीं', 'Start one — a poll settles the date in minutes.': 'एक बनाएँ, पोल से तारीख मिनटों में तय हो जाएगी।',
  "What's the plan?": 'क्या प्लान है?', 'Where? (optional)': 'कहाँ? (ज़रूरी नहीं)', 'Poll': 'पोल', 'Question': 'सवाल', 'Add option': 'विकल्प जोड़ें',
  '+ Add an option': '+ विकल्प जोड़ें', 'Voting closes:': 'वोटिंग बंद होगी:', "Who's bringing what": 'कौन क्या लाएगा', 'Item': 'चीज़',
  'Add item': 'चीज़ जोड़ें', '+ Add something to bring': '+ लाने की चीज़ जोड़ें', "I'll bring it": 'मैं लाऊँगा/लाऊँगी', 'Create plan': 'प्लान बनाएँ',
  'Give the plan a name': 'प्लान को नाम दें', 'Make or join a squad first': 'पहले स्क्वाड बनाएँ या जुड़ें', 'Plan with which squad?': 'किस स्क्वाड के साथ?',
  'You in?': 'आप आ रहे हैं?', "I'm in 🙌": 'आ रहा/रही हूँ 🙌', 'Maybe 🤔': 'शायद 🤔', 'Out 😔': 'नहीं 😔', 'closed': 'बंद',
  "Nudge people who haven't answered": 'जिन्होंने जवाब नहीं दिया उन्हें याद दिलाएँ', 'Add to calendar': 'कैलेंडर में जोड़ें', 'Change time': 'समय बदलें',
  'Delete plan': 'प्लान हटाएँ', 'Set a time first': 'पहले समय चुनें', 'Repeat every week': 'हर हफ़्ते दोहराएँ', 'Stop repeating': 'दोहराना बंद करें',
  'Share plan': 'प्लान शेयर करें', 'Every week': 'हर हफ़्ते', 'Pick a date and time first': 'पहले तारीख और समय चुनें',
  // Live location
  'Who is where': 'कौन कहाँ है', 'Share my location': 'मेरी लोकेशन शेयर करें', 'Stop sharing': 'शेयर करना बंद करें',
  'Only this squad can see it, only during this plan. Keep the app open while you share.':
      'सिर्फ़ यह स्क्वाड देख सकता है, सिर्फ़ इस प्लान के दौरान। शेयर करते समय ऐप खुला रखें।',
  'Nobody is sharing yet': 'अभी कोई शेयर नहीं कर रहा',
  // Money
  'Add expense': 'खर्च जोड़ें', 'Save expense': 'खर्च सेव करें', 'What was it?': 'किस चीज़ का खर्च?', 'Paid by': 'किसने दिए', 'Split': 'बँटवारा',
  'Equal': 'बराबर', 'Shares': 'हिस्से', 'Settle up': 'हिसाब चुकाएँ', 'Between others': 'बाकी लोगों के बीच', 'Mark received': 'मिल गए',
  'No expenses yet': 'अभी कोई खर्च नहीं', 'Nothing to settle for you 🎉': 'आपका कोई हिसाब बाकी नहीं 🎉',
  'Add what it was for and the amount': 'खर्च का नाम और रकम भरें', 'Pick who shares it': 'चुनें किस-किस में बँटेगा',
  'Tip: add your UPI ID in Edit profile so friends can pay you back in one tap.': 'सुझाव: प्रोफ़ाइल में UPI ID जोड़ें, दोस्त एक टैप में पैसे लौटा पाएँगे।',
  // Photo dump
  'Nothing here yet': 'यहाँ अभी कुछ नहीं', 'Be the first to drop photos from this plan.': 'इस प्लान की पहली फ़ोटो आप डालें।', 'Play recap': 'रीकैप चलाएँ',
  'same time next year? 🔁': 'अगले साल फिर? 🔁', 'Album saved — it opens without internet now ✓': 'एल्बम सेव हो गया, अब बिना इंटरनेट खुलेगा ✓',
  // Fun
  'week streak': 'हफ़्तों की स्ट्रीक', 'Badges': 'बैज', 'Leaderboard': 'लीडरबोर्ड', "Who's most likely to…": 'सबसे ज़्यादा कौन…', 'Ask the squad': 'स्क्वाड से पूछें',
  'Vote to see the results': 'नतीजे देखने के लिए वोट करें', 'Squad Wrapped': 'स्क्वाड रैप्ड', 'Your year together': 'साथ बिताया आपका साल',
  'Hang out in real life to earn badges.': 'बैज पाने के लिए असल में मिलें।', 'The Planner': 'प्लानर', 'Ride or Die': 'पक्का यार', 'Paparazzi': 'पैपराज़ी',
  'Chatterbox': 'बातूनी', 'The Bank': 'बैंक', 'Made the most plans': 'सबसे ज़्यादा प्लान बनाए', 'Showed up the most': 'सबसे ज़्यादा आए',
  'Added the most photos': 'सबसे ज़्यादा फ़ोटो डालीं', 'Sent the most messages': 'सबसे ज़्यादा मैसेज भेजे', 'Paid for the most': 'सबसे ज़्यादा पैसे दिए',
  // Discover
  'Area or city': 'इलाका या शहर', 'Near me': 'मेरे पास', 'Cafés': 'कैफ़े', 'Food': 'खाना', 'Movies': 'फ़िल्में', 'Outdoors': 'खुली जगहें', 'Play': 'खेल',
  'Sights': 'घूमने की जगहें', 'Plan here': 'यहाँ प्लान बनाएँ', 'Map': 'नक्शा', 'Call': 'कॉल', 'Website': 'वेबसाइट', 'Deals': 'ऑफ़र',
  'Where are you going?': 'कहाँ जा रहे हैं?', 'Type an area like “Bandra, Mumbai”, or tap Near me.': '“बांद्रा, मुंबई” जैसा इलाका लिखें, या “मेरे पास” दबाएँ।',
  'Nothing found nearby': 'आसपास कुछ नहीं मिला', 'Try another area or category.': 'दूसरा इलाका या कैटेगरी आज़माएँ।',
  // Settings
  'Edit profile': 'प्रोफ़ाइल बदलें', 'Look': 'रूप', 'Same as phone': 'फ़ोन जैसा', 'Light': 'लाइट', 'Dark': 'डार्क', 'Colour': 'रंग', 'Language': 'भाषा',
  'Likes, comments, follows': 'लाइक, कमेंट, फ़ॉलो', 'Chat messages': 'चैट मैसेज', 'Plans and reminders': 'प्लान और रिमाइंडर', 'Money and payments': 'पैसे और भुगतान',
  'Weekly summary': 'हफ़्ते का सारांश', 'Safety': 'सुरक्षा', 'Two-step login': 'दो-चरण लॉग इन', 'On': 'चालू', 'Off': 'बंद', 'Blocked people': 'ब्लॉक किए गए लोग',
  'Unblock': 'अनब्लॉक करें', 'Block': 'ब्लॉक करें', 'About': 'जानकारी', 'Send feedback': 'राय भेजें', 'Privacy policy': 'प्राइवेसी पॉलिसी', 'Terms of use': 'उपयोग की शर्तें',
  'Thanks! We read every message.': 'धन्यवाद! हम हर मैसेज पढ़ते हैं।', 'What should we fix or add?': 'हम क्या ठीक करें या जोड़ें?', 'Admin page': 'एडमिन पेज',
  'Smoothness': 'स्मूदनेस', 'This phone': 'यह फ़ोन',
  'Your phone is hot, so effects are resting.': 'फ़ोन गर्म है, इसलिए इफ़ेक्ट रुके हैं।',
  'Battery saver is on, so effects are resting.': 'बैटरी सेवर चालू है, इसलिए इफ़ेक्ट रुके हैं।',
  "Data Saver is on, so videos don't play by themselves.": 'डेटा सेवर चालू है, इसलिए वीडियो अपने आप नहीं चलेंगे।',
  'Reduce effects': 'इफ़ेक्ट कम करें', 'Account': 'अकाउंट', 'Bio': 'परिचय', 'Download my data': 'मेरा डेटा डाउनलोड करें',
  'Delete account': 'अकाउंट हटाएँ', 'UPI ID (for getting paid back)': 'UPI ID (पैसे वापस पाने के लिए)',
  'Turns off blur, confetti and parallax. Use on older phones.': 'ब्लर, कंफ़ेटी और पैरेलैक्स बंद करता है। पुराने फ़ोन के लिए।',
  'Change password': 'पासवर्ड बदलें', 'Log out on other devices': 'बाकी डिवाइस से लॉग आउट करें', 'Your password now': 'अभी का पासवर्ड',
  'New password (8+ characters)': 'नया पासवर्ड (कम से कम 8 अक्षर)', 'Type your password': 'अपना पासवर्ड लिखें', 'Turn on': 'चालू करें', 'Turn off': 'बंद करें',
  'Expense report (Excel)': 'खर्च की रिपोर्ट (Excel)', 'Copied': 'कॉपी हो गया', 'Join': 'जुड़ें', 'Cafés, movies, parks and more': 'कैफ़े, फ़िल्में, पार्क और बहुत कुछ',
  // Report
  'What is wrong?': 'क्या समस्या है?', 'Spam': 'स्पैम', 'Bullying or harassment': 'परेशान करना', 'Nudity': 'अश्लीलता', 'Violence': 'हिंसा', 'Hate': 'नफ़रत',
  'Scam or fraud': 'धोखाधड़ी', 'Someone under 18': '18 से कम उम्र', 'Self-harm': 'खुद को नुकसान', 'Something else': 'कुछ और',
  'Reported. Thank you, we will look at it.': 'रिपोर्ट हो गई। धन्यवाद, हम इसे देखेंगे।',
};

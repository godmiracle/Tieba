# TiebaLite 4.0-dev 接口梳理

> 扫描对象：`TiebaLite-4.0-dev`。本清单基于 Retrofit 接口定义、`RetrofitTiebaApi` 客户端配置、`MixedTiebaApiImpl` 调用链、protobuf 定义和源码中的直接 URL 静态扫描生成。

## 一、总体结论

- Retrofit 方法定义共 **129 个**，按 HTTP 方法与路径去重后共 **83 个端点**。同一路径出现多个方法，主要是 `Call`、`Deferred<ApiResult>`、`Flow` 三种异步包装或参数重载。
- 核心贴吧客户端域名有两个：旧/JSON 接口使用 `http://c.tieba.baidu.com`；protobuf 接口使用 `https://tiebac.baidu.com`。Web 与 Hybrid 接口使用 `https://tieba.baidu.com`。
- protobuf 请求不是直接把 proto 对象作为 `@Body`，而是统一封装为 `MyMultipartBody`，路径通常带 `cmd` 与 `format=protobuf`。
- 公共参数、Cookie、BDUSS、STOKEN、CUID、签名等由拦截器自动注入，因此下表“参数”主要列接口方法中额外声明的业务参数。

## 二、客户端与基础地址

| 客户端 | 基础地址 | 数据格式 | 主要用途 |
|---|---|---|---|
| `MiniTiebaApi` | `http://c.tieba.baidu.com` | JSON/表单 | 兼容旧版客户端接口 |
| `NewTiebaApi` | `http://c.tieba.baidu.com` | JSON/表单 | 消息、收藏等 8.2.2 接口 |
| `OfficialTiebaApi` | `http://c.tieba.baidu.com` | JSON/表单 | 官方 12.x JSON/表单接口 |
| `OfficialProtobufTiebaApi` | `https://tiebac.baidu.com` | protobuf | 官方 protobuf 主接口 |
| `WebTiebaApi` | `https://tieba.baidu.com` | JSON/表单 | 贴吧网页与移动网页接口 |
| `AppHybridTiebaApi` | `https://tieba.baidu.com` | JSON/表单 | 官方 App Hybrid 搜索/话题接口 |
| `SofireApi` | `动态 Sofire 地址` | 动态 | 百度 Sofire 风控请求 |
| `LiteApiInterface` | `按注解绝对地址/动态地址` | 动态 | 项目配置与通用文件下载 |

## 3、OfficialProtobufTiebaApi

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 首页个性化推荐 | `POST` | `https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264` | `personalizedFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<PersonalizedResponse>` | `MixedTiebaApiImpl`、`PersonalizedViewModel` |
| 用户关注的贴吧/喜欢的吧 | `POST` | `https://tiebac.baidu.com/c/f/concern/userlike?cmd=309474` | `userLikeFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<UserLikeResponse>` | `MixedTiebaApiImpl`、`ConcernViewModel` |
| 热门帖子列表 | `POST` | `https://tiebac.baidu.com/c/f/forum/hotThreadList?cmd=309661` | `hotThreadListFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<HotThreadListResponse>` | `MixedTiebaApiImpl`、`HotViewModel` |
| 话题列表 | `POST` | `https://tiebac.baidu.com/c/f/recommend/topicList?cmd=309289` | `topicListFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<TopicListResponse>` | `MixedTiebaApiImpl`、`HotTopicListViewModel` |
| 贴吧推荐 | `POST` | `https://tiebac.baidu.com/c/f/forum/forumrecommend?cmd=303011` | `forumRecommendFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<ForumRecommendResponse>` | `MixedTiebaApiImpl` |
| 贴吧首页/发现页导航 | `POST` | `https://tiebac.baidu.com/c/f/forum/forumGuide?cmd=309683&format=protobuf` | `forumGuideFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<ForumGuideResponse>` | `MixedTiebaApiImpl` |
| 贴吧主题列表（FRS） | `POST` | `https://tiebac.baidu.com/c/f/frs/page?cmd=301001` | `frsPageFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<FrsPageResponse>` | `MixedTiebaApiImpl` |
| 贴吧主题列表/标签分页 | `POST` | `https://tiebac.baidu.com/c/f/frs/threadlist?cmd=301002` | `threadListFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<ThreadListResponse>` | `MixedTiebaApiImpl` |
| 用户资料 | `POST` | `https://tiebac.baidu.com/c/u/user/profile?cmd=303012&format=protobuf` | `profileFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<ProfileResponse>` | `MixedTiebaApiImpl` |
| 帖子详情与楼层列表（PB） | `POST` | `https://tiebac.baidu.com/c/f/pb/page?cmd=302001&format=protobuf` | `pbPageFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<PbPageResponse>` | `MixedTiebaApiImpl` |
| 楼中楼回复列表 | `POST` | `https://tiebac.baidu.com/c/f/pb/floor?cmd=302002&format=protobuf` | `pbFloorFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<PbFloorResponse>` | `MixedTiebaApiImpl`、`SubPostsViewModel` |
| 发表回复 | `POST` | `https://tiebac.baidu.com/c/c/post/add?cmd=309731&format=protobuf` | `addPostFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<AddPostResponse>` | `MixedTiebaApiImpl` |
| 搜索联想 | `POST` | `https://tiebac.baidu.com/c/s/searchSug?cmd=309438&format=protobuf` | `searchSugFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<SearchSugResponse>` | `MixedTiebaApiImpl` |
| 贴吧详细信息 | `POST` | `https://tiebac.baidu.com/c/f/forum/getforumdetail?cmd=303021&format=protobuf` | `getForumDetailFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<GetForumDetailResponse>` | `MixedTiebaApiImpl`、`ForumDetailViewModel` |
| 吧务信息 | `POST` | `https://tiebac.baidu.com/c/f/forum/getBawuInfo?cmd=301007&format=protobuf` | `getBawuInfoFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<GetBawuInfoResponse>` | `MixedTiebaApiImpl` |
| 吧内等级信息 | `POST` | `https://tiebac.baidu.com/c/f/forum/getLevelInfo?cmd=301005&format=protobuf` | `getLevelInfoFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<GetLevelInfoResponse>` | `MixedTiebaApiImpl` |
| 吧会员信息 | `POST` | `https://tiebac.baidu.com/c/f/forum/getMemberInfo?cmd=301004&format=protobuf` | `getMemberInfoFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<GetMemberInfoResponse>` | `MixedTiebaApiImpl` |
| 吧规详情 | `POST` | `https://tiebac.baidu.com/c/f/forum/forumRuleDetail?cmd=309690&format=protobuf` | `forumRuleDetailFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<ForumRuleDetailResponse>` | `MixedTiebaApiImpl`、`ForumRuleDetailViewModel` |
| 用户发帖/回复记录 | `POST` | `https://tiebac.baidu.com/c/u/feed/userpost?cmd=303002&format=protobuf` | `userPostFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<UserPostResponse>` | `MixedTiebaApiImpl`、`UserPostViewModel` |
| 用户详细信息 | `POST` | `https://tiebac.baidu.com/c/u/user/getuserinfo?cmd=303024&format=protobuf` | `getUserInfoFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<GetUserInfoResponse>` | `MixedTiebaApiImpl` |
| 历史访问贴吧 | `POST` | `https://tiebac.baidu.com/c/f/forum/gethistoryforum?cmd=309601&format=protobuf` | `getHistoryForumFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<GetHistoryForumResponse>` | `MixedTiebaApiImpl` |
| 发布投票回复 | `POST` | `https://tiebac.baidu.com/c/c/post/addPollPost?cmd=309006&format=protobuf` | `addPollPostProtobuf` | `MyMultipartBody`（对应专用 Request proto） | `Flow<AddPollPostReponse>` | `MixedTiebaApiImpl`、`ThreadViewModel` |
| 贴吧通用标签列表 | `POST` | `https://tiebac.baidu.com/c/f/frs/generalTabList?cmd=309622&format=protobuf` | `generalTabListFlow` | `MyMultipartBody`（对应专用 Request proto） | `Flow<GeneralTabListResponse>` | `MixedTiebaApiImpl` |

## 4、OfficialTiebaApi

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 帖子详情与楼层列表（PB） | `POST` | `http://c.tieba.baidu.com/c/f/pb/page` | `threadContent`, `threadContentAsync` | `kz`(Field)、`pn`(Field)、`last`(Field)、`r`(Field)、`lz`(Field)、`st_type`(Field)、`back`(Field)、`floor_rn`(Field)、`mark`(Field)、`rn`(Field)、`with_floor`(Field)、`scr_dip`(Field)、`scr_h`(Field)、`scr_w`(Field)、`pid`(Field) | `Call<ThreadContentBean> / Deferred<ApiResult<ThreadContentBean>>` | `MixedTiebaApiImpl` |
| 提交不感兴趣 | `POST` | `http://c.tieba.baidu.com/c/c/excellent/submitDislike` | `submitDislike`, `submitDislikeFlow` | `dislike`(Field)、`dislike_from`(Field)、`stoken`(Field) | `Call<CommonResponse> / Flow<CommonResponse>` | `MixedTiebaApiImpl`、`PersonalizedViewModel` |
| 取消关注用户 | `POST` | `http://c.tieba.baidu.com/c/c/user/unfollow` | `unfollowFlow` | `portrait`(Field)、`tbs`(Field)、`_client_version`(Field)、`authsid`(Field)、`stoken`(Field)、`from_type`(Field)、`in_live`(Field)、`timestamp`(Field) | `Flow<CommonResponse>` | `MixedTiebaApiImpl`、`UserProfileViewModel` |
| 关注用户 | `POST` | `http://c.tieba.baidu.com/c/c/user/follow` | `followFlow` | `portrait`(Field)、`tbs`(Field)、`_client_version`(Field)、`authsid`(Field)、`stoken`(Field)、`from_type`(Field)、`in_live`(Field) | `Flow<FollowBean>` | `MixedTiebaApiImpl`、`UserProfileViewModel` |
| 获取账号关注贴吧列表 | `POST` | `http://c.tieba.baidu.com/c/f/forum/getforumlist` | `getForumListFlow` | `BDUSS`(Field)、`stoken`(Field)、`user_id`(Field)、`_client_version`(Field) | `Flow<GetForumListBean>` | `MixedTiebaApiImpl` |
| 多吧签到 | `POST` | `http://c.tieba.baidu.com/c/c/forum/msign` | `mSignFlow` | `forum_ids`(Field)、`tbs`(Field)、`_client_version`(Field)、`authsid`(Field)、`stoken`(Field)、`user_id`(Field) | `Flow<MSignBean>` | `MixedTiebaApiImpl` |
| 初始化用户名状态 | `POST` | `http://c.tieba.baidu.com/c/s/initNickname` | `initNickNameFlow` | `BDUSS`(Field)、`stoken`(Field)、`_client_version`(Field) | `Flow<InitNickNameBean>` | `MixedTiebaApiImpl` |
| 客户端登录/账号信息刷新 | `POST` | `http://c.tieba.baidu.com/c/s/login` | `loginFlow` | `bdusstoken`(Field)、`stoken`(Field)、`user_id`(Field)、`channel_id`(Field)、`channel_uid`(Field)、`_client_version`(Field)、`authsid`(Field) | `Flow<LoginBean>` | `MixedTiebaApiImpl` |
| 用户资料 | `POST` | `http://c.tieba.baidu.com/c/u/user/profile` | `profileFlow` | `stoken`(Field)、`tbs`(Field)、`uid`(Field)、`is_from_usercenter`(Field)、`need_post_count`(Field)、`page`(Field)、`pn`(Field)、`_client_version`(Field) | `Flow<Profile>` | `MixedTiebaApiImpl` |
| 修改个人资料 | `POST` | `http://c.tieba.baidu.com/c/c/profile/modify` | `profileModify` | `birthday_show_status`(Field)、`birthday_time`(Field)、`intro`(Field)、`sex`(Field)、`nick_name`(Field)、`stoken`(Field)、`cam`(Field)、`need_cam_decrypt`(Field)、`need_keep_nickname_flag`(Field) | `Flow<CommonResponse>` | `MixedTiebaApiImpl` |
| 修改头像 | `POST` | `http://c.tieba.baidu.com/c/c/img/portrait` | `imgPortrait` | `body`(Body) | `Flow<CommonResponse>` | `MixedTiebaApiImpl`、`EditProfileViewModel` |
| 首页个性化推荐 | `POST` | `http://c.tieba.baidu.com/c/f/excellent/personalized` | `personalizedFlow` | `load_type`(Field)、`pn`(Field)、`_client_version`(Field)、`cuid_gid`(Field)、`need_tags`(Field)、`page_thread_count`(Field)、`pre_ad_thread_count`(Field)、`sug_count`(Field)、`tag_code`(Field)、`q_type`(Field)、`need_forumlist`(Field)、`new_net_type`(Field)、`new_install`(Field)、`request_time`(Field)、`invoke_source`(Field)、`scr_dip`(Field)、`scr_h`(Field)、`scr_w`(Field) | `Flow<PersonalizedBean>` | `MixedTiebaApiImpl`、`PersonalizedViewModel` |
| 单吧签到 | `POST` | `http://c.tieba.baidu.com/c/c/forum/sign` | `signFlow` | `fid`(Field)、`kw`(Field)、`tbs`(Field)、`_client_version`(Field) | `Flow<SignResultBean>` | `MixedTiebaApiImpl`、`ForumViewModel` |
| 取消关注贴吧 | `POST` | `http://c.tieba.baidu.com/c/c/forum/unfavolike` | `unfavolike` | `fid`(Field)、`kw`(Field)、`tbs`(Field)、`_client_version`(Field)、`stoken`(Field) | `Flow<CommonResponse>` | `MixedTiebaApiImpl` |
| 收藏帖子列表 | `POST` | `http://c.tieba.baidu.com/c/f/post/threadstore` | `threadStoreFlow` | `rn`(Field)、`offset`(Field)、`_client_version`(Field)、`stoken`(Field)、`user_id`(Field) | `Flow<ThreadStoreBean>` | `MixedTiebaApiImpl`、`ThreadStoreViewModel` |
| 同步客户端状态 | `POST` | `http://c.tieba.baidu.com/c/s/sync` | `sync` | `_msg_status`(Field)、`_phone_screen`(Field)、`_pic_quality`(Field)、`board`(Field)、`brand`(Field)、`cam`(Field)、`di_diordna`(Field)、`iemi`(Field)、`incremental`(Field)、`md5`(Field)、`signmd5`(Field)、`package`(Field)、`versioncode`(Field)、`running_abi`(Field)、`support_abi`(Field)、`scr_dip`(Field)、`scr_h`(Field)、`scr_w`(Field)、`stoken`(Field) | `Flow<Sync>` | `MixedTiebaApiImpl` |
| 发表回复 | `POST` | `http://c.tieba.baidu.com/c/c/post/add` | `addPostFlow` | `content`(Field)、`fid`(Field)、`kw`(Field)、`tbs`(Field)、`tid`(Field)、`quote_id`(Field)、`repostid`(Field)、`reply_uid`(Field)、`name_show`(Field)、`anonymous`(Field)、`authsid`(Field)、`barrage_time`(Field)、`can_no_forum`(Field)、`entrance_type`(Field)、`from_fourm_id`(Field)、`is_ad`(Field)、`is_addition`(Field)、`is_barrage`(Field)、`is_feedback`(Field)、`is_giftpost`(Field)、`is_twzhibo_thread`(Field)、`new_vcode`(Field)、`post_from`(Field)、`takephoto_num`(Field)、`v_fid`(Field)、`v_fname`(Field)、`vcode_tag`(Field)、`_client_version`(Field)、`stoken`(Field) | `Flow<AddPostBean>` | `MixedTiebaApiImpl` |
| 取消收藏帖子 | `POST` | `http://c.tieba.baidu.com/c/c/post/rmstore` | `removeStoreFlow` | `tid`(Field)、`fid`(Field)、`tbs`(Field)、`stoken`(Field)、`user_id`(Field) | `Flow<CommonResponse>` | `MixedTiebaApiImpl`、`ThreadStoreViewModel`、`ThreadViewModel` |
| 收藏帖子 | `POST` | `http://c.tieba.baidu.com/c/c/post/addstore` | `addStoreAsync`, `addStoreFlow` | `data`(Field)、`stoken`(Field) | `Deferred<ApiResult<CommonResponse>> / Flow<CommonResponse>` | `MixedTiebaApiImpl`、`ThreadPage`、`ThreadViewModel` |
| 点赞或取消点赞 | `POST` | `http://c.tieba.baidu.com/c/c/agree/opAgree` | `agreeFlow` | `thread_id`(Field)、`post_id`(Field)、`op_type`(Field)、`obj_type`(Field)、`agree_type`(Field)、`cuid_gid`(Field)、`forum_id`(Field)、`personalized_rec_switch`(Field)、`tbs`(Field)、`stoken`(Field) | `Flow<AgreeBean>` | 未发现明确调用（可能为备用封装） |
| 客户端图片上传 | `POST` | `http://c.tieba.baidu.com/c/s/uploadPicture` | `uploadPicture` | `body`(Body) | `Flow<UploadPictureResultBean>` | `ImageUploader` |
| 检查举报权限/状态 | `POST` | `http://c.tieba.baidu.com/c/f/ueg/checkjubao` | `checkReport`, `checkReportAsync` | `category`(Field)、`reportParam`(FieldMap)、`stoken`(Field) | `Call<CheckReportBean> / Deferred<ApiResult<CheckReportBean>>` | `MixedTiebaApiImpl` |
| 吧务删除主题 | `POST` | `http://c.tieba.baidu.com/c/c/bawu/delthread` | `delThreadFlow` | `fid`(Field)、`word`(Field)、`z`(Field)、`tbs`(Field)、`src`(Field)、`is_vipdel`(Field)、`delete_my_thread`(Field)、`is_frs_mask`(Field) | `Flow<CommonResponse>` | `MixedTiebaApiImpl`、`ThreadViewModel` |
| 吧务删除回复 | `POST` | `http://c.tieba.baidu.com/c/c/bawu/delpost` | `delPostFlow` | `fid`(Field)、`word`(Field)、`z`(Field)、`pid`(Field)、`isfloor`(Field)、`src`(Field)、`is_vipdel`(Field)、`delete_my_post`(Field)、`tbs`(Field) | `Flow<CommonResponse>` | `MixedTiebaApiImpl`、`ThreadViewModel`、`SubPostsViewModel` |
| 用户关注的贴吧/喜欢的吧 | `POST` | `http://c.tieba.baidu.com/c/f/forum/like` | `userLikeForumFlow` | `page_no`(Field)、`page_size`(Field)、`uid`(Field)、`friend_uid`(Field)、`is_guest`(Field) | `Flow<UserLikeForumBean>` | `MixedTiebaApiImpl`、`UserLikeForumViewModel` |
| 楼中楼回复列表 | `POST` | `http://c.tieba.baidu.com/c/f/pb/floor` | `floor` | `kz`(Field)、`pn`(Field)、`pid`(Field)、`spid`(Field)、`rn`(Field) | `Call<SubFloorListBean>` | `MixedTiebaApiImpl` |
| 设置/取消拉黑用户 | `POST` | `http://c.tieba.baidu.com/c/c/user/setUserBlack` | `setUserBlackFlow` | `black_uid`(Field)、`tbs`(Field)、`perm_list`(Field)、`stoken`(Field) | `Flow<CommonResponse>` | `MixedTiebaApiImpl`、`UserProfileViewModel` |
| 查询用户拉黑状态 | `POST` | `http://c.tieba.baidu.com/c/u/user/getUserBlackInfo` | `getUserBlackFlow` | `black_uid`(Field)、`stoken`(Field) | `Flow<GetUserBlackInfoBean>` | `MixedTiebaApiImpl` |
| 贴吧首页/发现页导航 | `POST` | `http://c.tieba.baidu.com/c/f/forum/forumGuide` | `forumGuideFlow` | `sort_type`(Field)、`call_from`(Field)、`page_no`(Field)、`res_num`(Field)、`top_forum_num`(Field)、`tbs`(Field)、`stoken`(Field) | `Flow<ForumGuideBean>` | `MixedTiebaApiImpl` |

## 5、MiniTiebaApi

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 首页个性化推荐 | `POST` | `http://c.tieba.baidu.com/c/f/excellent/personalized` | `personalized`, `personalizedAsync`, `personalizedFlow` | `load_type`(Field)、`pn`(Field)、`_client_version`(Field)、`cuid_gid`(Field)、`need_tags`(Field)、`page_thread_count`(Field)、`pre_ad_thread_count`(Field)、`sug_count`(Field)、`tag_code`(Field)、`q_type`(Field)、`need_forumlist`(Field)、`new_net_type`(Field)、`new_install`(Field)、`request_time`(Field)、`invoke_source`(Field)、`scr_dip`(Field)、`scr_h`(Field)、`scr_w`(Field) | `Call<PersonalizedBean> / Deferred<ApiResult<PersonalizedBean>> / Flow<PersonalizedBean>` | `MixedTiebaApiImpl`、`PersonalizedViewModel` |
| 点赞或取消点赞 | `POST` | `http://c.tieba.baidu.com/c/c/agree/opAgree` | `agree`, `disagree`, `disagreeFlow`, `opAgreeFlow` | `post_id`(Field)、`thread_id`(Field)、`_client_version`(Field)、`cuid_gid`(Field)、`agree_type`(Field)、`obj_type`(Field)、`op_type`(Field)、`tbs`(Field)、`stoken`(Field) | `Call<AgreeBean> / Flow<AgreeBean>` | `MixedTiebaApiImpl`、`ThreadViewModel`、`SubPostsViewModel`、`TopicDetailViewModel`、`UserPostViewModel`、`ConcernViewModel`、`HotViewModel`、`PersonalizedViewModel`、`GeneralTabListViewModel`、`ForumThreadListViewModel` |
| 贴吧推荐 | `POST` | `http://c.tieba.baidu.com/c/f/forum/forumrecommend` | `forumRecommend`, `forumRecommendAsync`, `forumRecommendFlow` | `like_forum`(Field)、`recommend`(Field)、`topic`(Field) | `Call<ForumRecommend> / Deferred<ApiResult<ForumRecommend>> / Flow<ForumRecommend>` | `MixedTiebaApiImpl` |
| 贴吧主题列表（FRS） | `POST` | `http://c.tieba.baidu.com/c/f/frs/page` | `forumPage`, `forumPageAsync` | `kw`(Field)、`pn`(Field)、`sort_type`(Field)、`cid`(Field)、`is_good`(Field)、`q_type`(Field)、`st_type`(Field)、`with_group`(Field)、`rn`(Field)、`scr_dip`(Field)、`scr_h`(Field)、`scr_w`(Field) | `Call<ForumPageBean> / Deferred<ApiResult<ForumPageBean>>` | `MixedTiebaApiImpl` |
| 楼中楼回复列表 | `POST` | `http://c.tieba.baidu.com/c/f/pb/floor` | `floor` | `kz`(Field)、`pn`(Field)、`pid`(Field)、`spid`(Field)、`rn`(Field) | `Call<SubFloorListBean>` | `MixedTiebaApiImpl` |
| 用户关注的贴吧/喜欢的吧 | `POST` | `http://c.tieba.baidu.com/c/f/forum/like` | `userLikeForum` | `page_no`(Field)、`page_size`(Field)、`uid`(Field)、`friend_uid`(Field)、`is_guest`(Field) | `Call<UserLikeForumBean>` | `MixedTiebaApiImpl` |
| 用户发帖/回复记录 | `POST` | `http://c.tieba.baidu.com/c/u/feed/userpost` | `userPost` | `uid`(Field)、`pn`(Field)、`is_thread`(Field)、`rn`(Field)、`need_content`(Field) | `Call<UserPostBean>` | `MixedTiebaApiImpl` |
| 图片浏览页数据 | `POST` | `http://c.tieba.baidu.com/c/f/pb/picpage` | `picPage`, `picPageFlow` | `forum_id`(Field)、`kw`(Field)、`tid`(Field)、`pic_id`(Field)、`pic_index`(Field)、`obj_type`(Field)、`page_name`(Field)、`next`(Field)、`user_id`(Field)、`scr_h`(Field)、`scr_w`(Field)、`q_type`(Field)、`prev`(Field)、`not_see_lz`(Field) | `Call<PicPageBean> / Flow<PicPageBean>` | `MixedTiebaApiImpl`、`PhotoViewViewModel` |
| 用户资料 | `POST` | `http://c.tieba.baidu.com/c/u/user/profile` | `profile`, `profileFlow` | `uid`(Field)、`need_post_count`(Field) | `Call<ProfileBean> / Flow<ProfileBean>` | `MixedTiebaApiImpl` |
| 取消关注贴吧 | `POST` | `http://c.tieba.baidu.com/c/c/forum/unlike` | `unlikeForum`, `unlikeForumFlow` | `fid`(Field)、`kw`(Field)、`tbs`(Field) | `Call<CommonResponse> / Flow<CommonResponse>` | `MixedTiebaApiImpl`、`ForumViewModel`、`HomeViewModel` |
| 关注贴吧/关注吧列表 | `POST` | `http://c.tieba.baidu.com/c/c/forum/like` | `likeForum`, `likeForumFlow` | `fid`(Field)、`kw`(Field)、`tbs`(Field) | `Call<LikeForumResultBean> / Flow<LikeForumResultBean>` | `MixedTiebaApiImpl`、`ForumViewModel` |
| 单吧签到 | `POST` | `http://c.tieba.baidu.com/c/c/forum/sign` | `signAsync`, `signFlow` | `kw`(Field)、`tbs`(Field) | `Deferred<ApiResult<SignResultBean>> / Flow<SignResultBean>` | `MixedTiebaApiImpl`、`ForumViewModel` |
| 吧务删除主题 | `POST` | `http://c.tieba.baidu.com/c/c/bawu/delthread` | `delThread` | `fid`(Field)、`word`(Field)、`z`(Field)、`tbs`(Field)、`src`(Field)、`is_vipdel`(Field)、`delete_my_post`(Field) | `Call<CommonResponse>` | `MixedTiebaApiImpl` |
| 吧务删除回复 | `POST` | `http://c.tieba.baidu.com/c/c/bawu/delpost` | `delPost` | `fid`(Field)、`word`(Field)、`z`(Field)、`pid`(Field)、`tbs`(Field)、`isfloor`(Field)、`src`(Field)、`is_vipdel`(Field)、`delete_my_post`(Field) | `Call<CommonResponse>` | `MixedTiebaApiImpl` |
| 吧内搜索帖子 | `POST` | `http://c.tieba.baidu.com/c/s/searchpost` | `searchPost`, `searchPostAsync` | `word`(Field)、`kw`(Field)、`pn`(Field)、`rn`(Field)、`only_thread`(Field)、`sm`(Field) | `Call<SearchPostBean> / Deferred<ApiResult<SearchPostBean>>` | `MixedTiebaApiImpl` |
| 搜索用户 | `GET` | `http://c.tieba.baidu.com/mo/q/search/user` | `searchUser` | `word`(Query)、`_client_version`(Query)、`cuid_gid`(Query) | `Call<SearchUserBean>` | `MixedTiebaApiImpl` |
| 检查举报权限/状态 | `POST` | `http://c.tieba.baidu.com/c/f/ueg/checkjubao` | `checkReport` | `category`(Field)、`reportParam`(FieldMap)、`stoken`(Field) | `Call<CheckReportBean>` | `MixedTiebaApiImpl` |
| 发表主题 | `POST` | `http://c.tieba.baidu.com/c/c/thread/add` | `addThreadFlow` | `content`(Field)、`kw`(Field)、`fid`(Field)、`title`(Field)、`is_hide`(Field)、`is_ntitle`(Field)、`is_feedback`(Field)、`reply_uid`(Field)、`takephoto_num`(Field)、`z_id`(Field)、`name_show`(Field)、`entrance_type`(Field)、`vcode_tag`(Field)、`new_vcode`(Field)、`anonymous`(Field)、`call_from`(Field)、`can_no_forum`(Field)、`cuid_gid`(Field)、`tbs`(Field)、`stoken`(Field) | `Flow<AddThreadBean>` | `MixedTiebaApiImpl` |

## 6、NewTiebaApi

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 消息入口/未读统计 | `POST` | `http://c.tieba.baidu.com/c/s/msg` | `msg`, `msgFlow` | `bookmark`(Field) | `Call<MsgBean> / Flow<MsgBean>` | `MixedTiebaApiImpl` |
| 收藏帖子列表 | `POST` | `http://c.tieba.baidu.com/c/f/post/threadstore` | `threadStore` | `rn`(Field)、`offset`(Field)、`user_id`(Field) | `Call<ThreadStoreBean>` | `MixedTiebaApiImpl` |
| 取消收藏帖子 | `POST` | `http://c.tieba.baidu.com/c/c/post/rmstore` | `removeStore` | `tid`(Field)、`tbs`(Field) | `Call<CommonResponse>` | `MixedTiebaApiImpl` |
| 收藏帖子 | `POST` | `http://c.tieba.baidu.com/c/c/post/addstore` | `addStore` | `data`(Field)、`tbs`(Field) | `Call<CommonResponse>` | `MixedTiebaApiImpl` |
| 回复我的消息 | `POST` | `http://c.tieba.baidu.com/c/u/feed/replyme` | `replyMe`, `replyMeAsync`, `replyMeFlow` | `pn`(Field) | `Call<MessageListBean> / Deferred<ApiResult<MessageListBean>> / Flow<MessageListBean>` | `MixedTiebaApiImpl`、`NotificationsListViewModel` |
| @我的消息 | `POST` | `http://c.tieba.baidu.com/c/u/feed/atme` | `atMe`, `atMeAsync`, `atMeFlow` | `pn`(Field) | `Call<MessageListBean> / Deferred<ApiResult<MessageListBean>> / Flow<MessageListBean>` | `MixedTiebaApiImpl`、`NotificationsListViewModel` |
| 收到的赞消息 | `POST` | `http://c.tieba.baidu.com/c/u/feed/agreeme` | `agreeMe` | `pn`(Field) | `Call<MessageListBean>` | `MixedTiebaApiImpl` |

## 7、AppHybridTiebaApi

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 搜索贴吧 | `GET` | `https://tieba.baidu.com/mo/q/search/forum` | `searchForumFlow` | `word`(Query)、`Referer`(Header) | `Flow<SearchForumBean>` | `MixedTiebaApiImpl`、`SearchForumViewModel` |
| 搜索帖子 | `GET` | `https://tieba.baidu.com/mo/q/search/thread` | `searchThreadFlow` | `word`(Query)、`pn`(Query)、`st`(Query)、`tt`(Query)、`rn`(Query)、`fname`(Query)、`ct`(Query)、`is_use_zonghe`(Query)、`cv`(Query)、`Referer`(Header) | `Flow<SearchThreadBean>` | `MixedTiebaApiImpl`、`SearchThreadViewModel` |
| 搜索用户 | `GET` | `https://tieba.baidu.com/mo/q/search/user` | `searchUserFlow` | `word`(Query)、`Referer`(Header) | `Flow<SearchUserBean>` | `MixedTiebaApiImpl`、`SearchUserViewModel` |
| 话题详情 | `GET` | `https://tieba.baidu.com/mo/q/newtopic/topicDetail` | `topicDetailFlow` | `topic_id`(Query)、`topic_name`(Query)、`is_new`(Query)、`is_share`(Query)、`pn`(Query)、`rn`(Query)、`offset`(Query)、`last_id`(Query)、`derivative_to_pic_id`(Query) | `Flow<TopicDetailBean>` | `MixedTiebaApiImpl`、`TopicDetailViewModel` |
| 发布投票回复 | `GET` | `https://tieba.baidu.com/c/c/post/addPollPost` | `addPollPost` | `forum_id`(Query)、`thread_id`(Query)、`options`(Query) | `Flow<CommonResponse>` | `MixedTiebaApiImpl` |

## 8、WebTiebaApi

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 动态 URL 请求/文件流下载 | `GET` | `<dynamic @Url>` | `follow`, `unfollow` | `url`(Url) | `Call<CommonResponse>` | `MixedTiebaApiImpl` |
| Web 贴吧首页数据 | `GET` | `https://tieba.baidu.com/mg/o/getForumHome` | `getForumHomeAsync` | `st`(Query)、`pn`(Query)、`rn`(Query)、`eqid`(Query)、`refer`(Query) | `Deferred<ApiResult<ForumHome>>` | `MixedTiebaApiImpl` |
| 用户资料 | `GET` | `https://tieba.baidu.com/mg/o/profile` | `myProfileAsync` | `format`(Query)、`eqid`(Query)、`refer`(Query) | `Deferred<ApiResult<com.huanchengfly.tieba.post.api.models.web.Profile>>` | `MixedTiebaApiImpl` |
| 热议榜/热门内容 | `GET` | `https://tieba.baidu.com/mo/q/hotMessage/main` | `hotTopicMain` | `topic_id`(Query)、`yuren_rand`(Query)、`topic_name`(Query)、`pmy_topic_ext`(Query) | `Call<HotTopicMainBean>` | 未发现明确调用（可能为备用封装） |
| 热议榜/热门内容 | `GET` | `https://tieba.baidu.com/mo/q/hotMessage/forum` | `hotTopicForum` | `topic_id`(Query)、`yuren_rand`(Query)、`topic_name`(Query)、`pmy_topic_ext`(Query) | `Call<HotTopicForumBean>` | 未发现明确调用（可能为备用封装） |
| 热议榜/热门内容 | `GET` | `https://tieba.baidu.com/mo/q/hotMessage/thread` | `hotTopicThread` | `topic_id`(Query)、`yuren_rand`(Query)、`topic_name`(Query)、`pmy_topic_ext`(Query)、`page`(Query)、`num`(Query)、`forum_id`(Query) | `Call<HotTopicThreadBean>` | 未发现明确调用（可能为备用封装） |
| 热议榜/热门内容 | `GET` | `https://tieba.baidu.com/mo/q/hotMessage` | `hotTopic` | `topic_id`(Query)、`topic_name`(Query)、`fr`(Query) | `Call<HotTopicBean>` | 未发现明确调用（可能为备用封装） |
| 热议榜/热门内容 | `GET` | `https://tieba.baidu.com/mo/q/hotMessage/list?fr=newwise` | `hotMessageList` | 无显式参数 | `Call<HotMessageListBean>` | `MixedTiebaApiImpl` |
| Web 贴吧页面数据 | `GET` | `https://tieba.baidu.com/f` | `frs`, `frsAsync` | `kw`(Query)、`pn`(Query)、`sort_type`(Query)、`cid`(Query)、`lm`(Query)、`fr`(Query) | `Call<ForumBean> / Deferred<ApiResult<ForumBean>>` | `MixedTiebaApiImpl` |
| Web 我的页面信息 | `GET` | `https://tieba.baidu.com/mo/q/newmoindex?need_user=1` | `myInfo`, `myInfoAsync`, `myInfoFlow` | 无显式参数 | `Call<MyInfoBean> / Deferred<ApiResult<MyInfoBean>> / Flow<MyInfoBean>` | `MixedTiebaApiImpl` |
| 搜索贴吧 | `GET` | `https://tieba.baidu.com/mo/q/search/forum` | `searchForum` | `word`(Query) | `Call<SearchForumBean>` | `MixedTiebaApiImpl` |
| 搜索帖子 | `GET` | `https://tieba.baidu.com/mo/q/search/thread` | `searchThread` | `word`(Query)、`pn`(Query)、`st`(Query)、`tt`(Query)、`ct`(Query) | `Call<SearchThreadBean>` | `MixedTiebaApiImpl` |
| Web 图片上传 | `POST` | `https://tieba.baidu.com/mo/q/cooluploadpic` | `webUploadPic` | `pic`(Field)、`type`(Query)、`r`(Query) | `Call<WebUploadPicBean>` | `MixedTiebaApiImpl` |
| Web 发帖/回复 | `POST` | `https://tieba.baidu.com/mo/q/apubpost` | `webReply`, `webReplyAsync` | `_t`(Query)、`co`(Field)、`_t`(Field)、`tag`(Field)、`upload_img_info`(Field)、`fid`(Field)、`src`(Field)、`word`(Field)、`tbs`(Field)、`z`(Field)、`lp`(Field)、`nick_name`(Field)、`pid`(Field)、`lzl_id`(Field)、`floor`(Field)、`_BSK`(Field) | `Call<WebReplyResultBean> / Deferred<ApiResult<WebReplyResultBean>>` | `MixedTiebaApiImpl` |

## 9、SofireApi

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 动态 URL 请求/文件流下载 | `POST` | `<dynamic @Url>` | `post` | `url`(Url)、`skey`(Query)、`body`(Body) | `Flow<SofireResponse>` | `SofireUtils` |

## 10、LiteApiInterface

| 功能 | 方法 | 路径 | Retrofit 方法 | 显式业务参数 | 返回类型 | 使用情况 |
|---|---|---|---|---|---|---|
| 项目壁纸配置 | `GET` | `https://huancheng65.github.io/TiebaLite/wallpapers.json` | `wallpapersAsync` | 无显式参数 | `Deferred<ApiResult<List<String>>>` | 未发现明确调用（可能为备用封装） |
| 动态 URL 请求/文件流下载 | `GET` | `<dynamic @Url>` | `streamUrl` | `url`(Url) | `ResponseBody` | 未发现明确调用（可能为备用封装） |

## 十一、protobuf 请求结构定位

每个 protobuf 端点都通过 `buildProtobufRequestBody(request)` 封装为 `MyMultipartBody`。业务请求对象在 `MixedTiebaApiImpl` 中构造，对应的定义位于：

- `app/src/main/protos/<模块>/<模块>Request.proto`：外层请求，一般包含 `CommonRequest` 与业务 `data`。
- `app/src/main/protos/<模块>/<模块>RequestData.proto`：业务字段。
- `app/src/main/protos/<模块>/<模块>Response.proto`：外层响应。
- `app/src/main/protos/<模块>/<模块>ResponseData.proto`：业务响应字段。

例如帖子详情端点 `/c/f/pb/page` 对应 `PbPageRequest.proto`、`PbPageRequestData.proto`、`PbPageResponse.proto` 和 `PbPageResponseData.proto`；楼中楼端点 `/c/f/pb/floor` 对应 `PbFloor` 目录。项目没有为每个请求提供 `ProtobufRequest.xxxRequest()` 工厂方法，`ProtobufRequest.kt` 主要负责公共请求字段和请求体封装。

## 十二、公共参数、认证与签名

### 1. JSON/表单客户端公共参数

`CommonParamInterceptor` 默认注入：`BDUSS`、`_client_id`、`_client_type=2`、`_os_version`、`model`、`net_type=1`、`_phone_imei`、`timestamp`。不同客户端还会补充 `_client_version`、`from`、`cuid`、`cuid_galaxy2`、`oaid` 等。

### 2. 登录态

- 客户端接口主要使用表单中的 `BDUSS`、`stoken`、`tbs`，以及请求头 `client_user_token`。
- Web/Hybrid 接口通过 Cookie 注入 `BDUSS`、`STOKEN`、`BAIDUID`、`BAIDUZID` 等。
- 标有自定义 `force_login: true` 请求头的方法，会在请求发出前由 `ForceLoginInterceptor` 检查登录状态。

### 3. 签名

- 旧版客户端请求由 `SortAndSignInterceptor("tiebaclient!!!")` 对参数排序并生成 `sign`。
- protobuf 接口请求头带 `x_bd_data_type: protobuf`，请求体使用项目的 `MyMultipartBody`。

## 十三、源码中的非 Retrofit 固定 URL

| 地址/模式 | 用途 |
|---|---|
| `https://wappass.baidu.com/passport?login&u=...` | 网页登录入口，登录成功后监听贴吧跳转并提取 Cookie |
| `https://wappass.baidu.com/static/manage-chunk/change-username.html#/showUsername` | 百度账号修改用户名页面 |
| `https://tieba.baidu.com/f?kw={forumName}` | 在浏览器中打开指定贴吧 |
| `https://tieba.baidu.com/p/{threadId}` | 在浏览器中打开帖子 |
| `https://tiebac.baidu.com/c/p/voice?voice_md5={md5}&play_from=pb_voice_play` | 帖子语音播放资源 |
| `https://tieba.baidu.com/mo/q/hybrid-main-service/uegServiceCenter?...` | 贴吧用户服务中心 Hybrid 页面 |
| `com.baidu.tieba://unidispatch/pb?...` | 跳转官方贴吧 App 的帖子或楼中楼 Scheme |
| `https://huancheng65.github.io/TiebaLite/wallpapers.json` | TiebaLite 壁纸配置 |

## 十四、按业务功能归类的接口索引

### 首页与推荐
`/c/f/excellent/personalized`、`/c/f/forum/hotThreadList`、`/c/f/recommend/topicList`、`/c/f/forum/forumrecommend`、`/c/f/forum/forumGuide`。

### 贴吧与主题列表
`/c/f/frs/page`、`/c/f/frs/threadlist`、`/c/f/frs/generalTabList`、`/c/f/forum/getforumdetail`、`/c/f/forum/getLevelInfo`、`/c/f/forum/getMemberInfo`、`/c/f/forum/forumRuleDetail`。

### 帖子详情与互动
`/c/f/pb/page`、`/c/f/pb/floor`、`/c/c/agree/opAgree`、`/c/c/post/add`、`/c/c/thread/add`、`/c/c/post/addPollPost`、`/c/c/excellent/submitDislike`。

### 收藏、关注与签到
`/c/f/post/threadstore`、`/c/c/post/addstore`、`/c/c/post/rmstore`、`/c/c/forum/like`、`/c/c/forum/unlike`、`/c/c/forum/unfavolike`、`/c/c/forum/sign`、`/c/c/forum/msign`、`/c/c/user/follow`、`/c/c/user/unfollow`。

### 用户与消息
`/c/u/user/profile`、`/c/u/user/getuserinfo`、`/c/u/feed/userpost`、`/c/s/msg`、`/c/u/feed/replyme`、`/c/u/feed/atme`、`/c/u/feed/agreeme`、拉黑相关接口。

### 搜索
`/mo/q/search/forum`、`/mo/q/search/thread`、`/mo/q/search/user`、`/c/s/searchpost`、`/c/s/searchSug`。

### 管理与举报
`/c/c/bawu/delthread`、`/c/c/bawu/delpost`、`/c/f/ueg/checkjubao`、`/c/f/forum/getBawuInfo`。

## 十五、注意事项

1. 这些是从客户端源码提取的百度贴吧内部接口，并非百度公开、稳定承诺的开放 API；路径、参数、签名和风控规则都可能随官方客户端升级而失效。
2. 表中基础地址按项目当前配置记录；部分客户端仍使用 `http://c.tieba.baidu.com`，真实请求是否被服务端重定向到 HTTPS 取决于运行环境与服务端策略。
3. `Call`、`Deferred`、`Flow` 同名端点不代表多个服务端接口，仅表示项目提供了不同调用方式。
4. protobuf 表内的业务字段应以 `app/src/main/protos/<模块>/<模块>RequestData.proto` 为准；公共设备参数则由 `CommonRequest`/拦截器统一补充。
5. “未发现明确调用”只代表静态扫描没有找到业务引用，可能是兼容旧版本、预留接口或通过反射/间接封装调用。

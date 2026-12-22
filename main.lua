local mod = { manages_status = true }

local TARGET_TYPE = 'Lens.Gameplay.Modules.BigWorld.NewBigWorldCameraTacticsManager'
local RIDER_TYPE = 'Lens.Gameplay.Modules.BigWorld.RiderCameraTacticsManager'

-- 战斗锁定/跟随类镜头：同样保持完整效果（FOV＋机位高度＋水平偏移＋角色偏转），不切回原版。
local FULL_EFFECT_TACTICS = {
  ['Lens.Gameplay.Modules.BigWorld.LookAtCameraTacticsManager'] = true,
  [RIDER_TYPE] = true,
}

-- 这些才是会贴近角色的真特写：按“特写效果强度”收小偏移，FOV 相对该镜头原生值温和压一点。
-- v0.4.4：KiboCatchCameraTacticsManager（星结模式瞄准敌人）不在此名单——实测特写强度>0 时叠加
-- FOV/偏移会和它的瞄准镜头打架而抖（用户验证强度=0 不抖），整段交还原生相机（走 pause_for_other）。
-- v0.5.1：UltimateSkillCameraTacticsManager（角色放大招的演出 CG，原生 FOV 约36°）不在此名单——
-- 它已是演出镜头，叠加特写偏移(-12.6cm/-42×30%、+16.5cm)会把 CG 推歪；整段交还原生相机。
-- 其余镜头（菜单、加载、未知/外部托管相机）也交给游戏原生。
local KEEP_ACTIVE_TACTICS = {
  ['Lens.Gameplay.Modules.BigWorld.SkillTimelineCameraTacticsManager'] = true,
  ['Lens.Gameplay.Modules.BigWorld.PetBreakSkillCameraTacticsManager'] = true,
  ['Lens.Gameplay.Modules.BigWorld.BossBigCourageCameraTacticsManager'] = true,
}

local INIT_SOURCE = [==[
if rawget(_G,'__AZURLUA_CAMERA_ZOOM') ~= nil then
  local old=rawget(_G,'__AZURLUA_CAMERA_ZOOM')
  if old.dispose then pcall(old.dispose) end
end
local U=CS.UnityEngine
local state={records={},pct=100,active_id=nil,registered=false,last_error=nil,main=nil,paused=false}
local function apply_lens(rec)
  local vc=rec.vc
  local lens=vc.m_Lens
  local target=rec.cur_fov or rec.want
  if math.abs(lens.FieldOfView-target)>0.02 then
    lens.FieldOfView=target
    vc.m_Lens=lens
  end
  return vc.m_Lens.FieldOfView
end
local function instance_id(obj)
  local ok,id=pcall(function() return obj:GetInstanceID() end)
  if ok and id~=nil then return tostring(id) end
  return tostring(obj)
end
local function restore_pending(rec)
  if rec.pending_vcs then
    for _,item in pairs(rec.pending_vcs) do
      pcall(function()
        local lens=item.vc.m_Lens
        lens.FieldOfView=item.orig
        item.vc.m_Lens=lens
      end)
    end
    rec.pending_vcs=nil
  end
end
local function restore_other(rec, keep_fov)
  if rec.other_vc and rec.other_vc_orig then
    local fov=rec.other_vc_orig
    if keep_fov then fov=rec.cur_fov or rec.want or fov end
    pcall(function()
      local lens=rec.other_vc.m_Lens
      lens.FieldOfView=fov
      rec.other_vc.m_Lens=lens
    end)
    if keep_fov then
      rec.pending_vcs=rec.pending_vcs or {}
      rec.pending_vcs[instance_id(rec.other_vc)]={vc=rec.other_vc, orig=rec.other_vc_orig}
    end
  end
  rec.other_vc=nil
  rec.other_vc_orig=nil
  rec.other_last_written=nil
  rec.closeup_native=nil
  rec.closeup_target=nil
end
local function attach_other(rec, vc)
  if not vc then return false end
  if rec.other_vc==vc then return true end
  restore_other(rec, true)
  local ok,lens=pcall(function() return vc.m_Lens end)
  if not ok or not lens then return false end
  local ok2,fov=pcall(function() return lens.FieldOfView end)
  if not ok2 or type(fov)~='number' then return false end
  local pid=instance_id(vc)
  local prev_orig=nil
  if rec.pending_vcs and rec.pending_vcs[pid] then
    prev_orig=rec.pending_vcs[pid].orig
    rec.pending_vcs[pid]=nil
  end
  rec.other_vc=vc
  rec.other_vc_orig=prev_orig or fov
  -- 重接曾被我们留过平滑值的 vc 时，把残留值记成“上次写入”，避免它被当成原生 FOV 基准。
  rec.other_last_written=prev_orig and (rec.cur_fov or prev_orig) or nil
  return true
end
local function same_quat(a,b)
  return a and b and math.abs(a.x-b.x)<0.00001 and math.abs(a.y-b.y)<0.00001 and math.abs(a.z-b.z)<0.00001 and math.abs(a.w-b.w)<0.00001
end
state.precull_registered=false
state.precull_fires=0
state.precull_fired_once=false
state.precull_error=nil
function state.on_precull(cam)
  pcall(function()
    if state.paused or not state.active_id then return end
    local rec=state.records[state.active_id]
    if not rec then return end
    local main=state.main or rec.cam
    if not main then return end
    local target=rec.cur_fov or rec.want
    if target and target>1 then
      -- 不比较 cam 身份（XLua 委托传回的包装可能 ≠ state.main），直接写主相机。
      main.fieldOfView=target
      state.precull_fires=state.precull_fires+1
      state.precull_fired_once=true
    end
  end)
end
local function install_precull()
  if state.precull_registered then return true end
  local function wrap(old)
    return function(cam)
      if old then pcall(old,cam) end
      state.on_precull(cam)
    end
  end
  pcall(function()
    local old=U.Camera.onPreCull
    local cb=wrap(old)
    U.Camera.onPreCull=cb
    state.precull_old=old
    state.precull_cb=cb
  end)
  pcall(function()
    local old=U.Camera.onPreRender
    local cb=wrap(old)
    U.Camera.onPreRender=cb
    state.prerender_old=old
    state.prerender_cb=cb
  end)
  local a=state.precull_cb~=nil and U.Camera.onPreCull~=nil
  local b=state.prerender_cb~=nil and U.Camera.onPreRender~=nil
  if a or b then
    state.precull_registered=true
    state.precull_error=nil
    return true
  end
  state.precull_error='onPreCull_onPreRender_not_set'
  return false
end
install_precull()
state.cm_registered=false
state.cm_fired_once=false
state.cm_fires=0
state.cm_error=nil
function state.on_cm_update(brain)
  pcall(function()
    if state.paused or not state.active_id then return end
    local rec=state.records[state.active_id]
    if not rec then return end
    local main=state.main or rec.cam
    if not main then return end
    local target=rec.cur_fov or rec.want
    if target and target>1 then
      main.fieldOfView=target
      state.cm_fires=state.cm_fires+1
      state.cm_fired_once=true
    end
  end)
end
local function install_cm_hook()
  if state.cm_registered then return true end
  local cb=function(brain) state.on_cm_update(brain) end
  state.cm_cb=cb
  pcall(function()
    local ev=CS.Cinemachine.CinemachineCore.CameraUpdatedEvent
    if ev~=nil then
      CS.Cinemachine.CinemachineCore.CameraUpdatedEvent=ev+cb
      state.cm_registered=true
    end
  end)
  if not state.cm_registered then
    pcall(function()
      CS.Cinemachine.CinemachineCore.CameraUpdatedEvent:Add(cb)
      state.cm_registered=true
    end)
  end
  if not state.cm_registered then
    pcall(function()
      CS.Cinemachine.CinemachineCore.add_CameraUpdatedEvent(cb)
      state.cm_registered=true
    end)
  end
  if state.cm_registered then
    state.cm_error=nil
    return true
  end
  state.cm_error='CameraUpdatedEvent subscription unavailable'
  return false
end
install_cm_hook()
state.smoothing_enabled=true
local SMOOTH_TAU=1.0
local function step_smooth(rec,target_fov)
  if state.smoothing_enabled==false then
    rec.cur_fov=target_fov
    rec.cur_h=rec.height_delta or 0
    rec.cur_x=rec.horiz_delta or 0
    return
  end
  local frame,dt=nil,nil
  pcall(function() frame=U.Time.frameCount; dt=U.Time.unscaledDeltaTime end)
  if frame~=nil and rec.smooth_frame==frame then return end
  rec.smooth_frame=frame
  if not dt or dt<0 or dt>0.25 then dt=0.016 end
  if rec.cur_fov==nil then rec.cur_fov=target_fov end
  if rec.cur_h==nil then rec.cur_h=rec.height_delta or 0 end
  if rec.cur_x==nil then rec.cur_x=rec.horiz_delta or 0 end
  local alpha=1-math.exp(-dt/SMOOTH_TAU)
  rec.cur_fov=rec.cur_fov+(target_fov-rec.cur_fov)*alpha
  rec.cur_h=rec.cur_h+((rec.height_delta or 0)-rec.cur_h)*alpha
  rec.cur_x=rec.cur_x+((rec.horiz_delta or 0)-rec.cur_x)*alpha
  if math.abs(target_fov-rec.cur_fov)<0.02 then rec.cur_fov=target_fov end
  if math.abs((rec.height_delta or 0)-rec.cur_h)<0.0002 then rec.cur_h=rec.height_delta or 0 end
  if math.abs((rec.horiz_delta or 0)-rec.cur_x)<0.0002 then rec.cur_x=rec.horiz_delta or 0 end
end
function state.render()
  local id=state.active_id
  if state.paused or not id then return end
  local rec=state.records[id]
  if not rec then return end
  local ok,err=pcall(function()
    local cam=state.main
    local ratio=1-(100-(rec.pct or 100))/100*(rec.closeup_strength or 0)
    -- 1) 先算目标 FOV（特写要先读它自己的原生值）
    local target_fov=rec.want
    if rec.mode=='closeup' then
      if rec.other_vc then
        local lens=rec.other_vc.m_Lens
        local raw=lens.FieldOfView
        local native=rec.closeup_native
        if rec.other_last_written==nil or math.abs(raw-rec.other_last_written)>0.001 then
          if rec.want and math.abs(raw-rec.want)<0.02 then
            native=rec.base or raw
          else
            native=raw
          end
          rec.closeup_native=native
        end
        if native==nil then native=rec.other_vc_orig or rec.base or raw end
        rec.closeup_native=native
        local target=native*ratio
        if target<5 then target=5 end
        rec.closeup_target=target
        target_fov=target
      elseif cam then
        local raw=cam.fieldOfView
        local native=rec.closeup_native
        if rec.want and math.abs(raw-rec.want)<0.02 then
          native=rec.base or raw
        elseif rec.last_cam_fov==nil or math.abs(raw-rec.last_cam_fov)>0.001 then
          native=raw
        end
        if native==nil then native=rec.base or raw end
        rec.closeup_native=native
        local target=native*ratio
        if target<5 then target=5 end
        rec.closeup_target=target
        target_fov=target
      end
    end
    -- 2) 平滑：只给全套镜头（大世界/锁定/坐骑）用；真特写（含星结 KiboCatch）直接贴合目标，
    --    否则平滑值与游戏每帧改写的活动 vc FOV 互拉会抖（v0.1.9 不抖就是因为特写是即时的）。
    if rec.mode=='closeup' then
      rec.cur_fov=target_fov or rec.want or 0
      rec.cur_h=rec.height_delta or 0
      rec.cur_x=rec.horiz_delta or 0
    else
      step_smooth(rec,target_fov or rec.want or 0)
    end
    local cur=rec.cur_fov or target_fov or rec.want
    -- 3) 写平滑后的 FOV
    if rec.mode=='closeup' then
      if rec.other_vc then
        pcall(function()
          local lens=rec.other_vc.m_Lens
          lens.FieldOfView=cur
          rec.other_vc.m_Lens=lens
        end)
        rec.other_last_written=cur
        if cam then cam.fieldOfView=cur end
      elseif cam then
        cam.fieldOfView=cur
        rec.last_cam_fov=cur
      end
    else
      apply_lens(rec)
      if rec.other_vc then
        pcall(function()
          local lens=rec.other_vc.m_Lens
          lens.FieldOfView=cur
          rec.other_vc.m_Lens=lens
        end)
        rec.other_last_written=cur
        rec.closeup_native=nil
      end
      if cam then
        cam.fieldOfView=cur
        rec.last_cam_fov=cur
      end
    end
    if cam then
      local tf=cam.transform
      local pos=tf.position
      local prev=rec.last_shifted_pos
      local prevOff=rec.last_shift_offset
      local baseX,baseY,baseZ=pos.x,pos.y,pos.z
      local is_ours=false
      if prev and prevOff and math.abs(pos.x-prev.x)<0.00001 and math.abs(pos.y-prev.y)<0.00001 and math.abs(pos.z-prev.z)<0.00001 then
        is_ours=true
        baseX=pos.x-prevOff.x
        baseY=pos.y-prevOff.y
        baseZ=pos.z-prevOff.z
      end
      local hx=rec.cur_x or rec.horiz_delta or 0
      local hy=rec.cur_h or rec.height_delta or 0
      local ox,oy,oz=0,0,0
      if math.abs(hx)>0.00001 then
        local right=tf.right
        ox=right.x*hx
        oy=right.y*hx
        oz=right.z*hx
      end
      oy=oy+hy
      if math.abs(ox)>0.00001 or math.abs(oy)>0.00001 or math.abs(oz)>0.00001 then
        local nx,ny,nz=baseX+ox,baseY+oy,baseZ+oz
        tf.position=U.Vector3(nx,ny,nz)
        rec.last_shifted_pos={x=nx,y=ny,z=nz}
        rec.last_shift_offset={x=ox,y=oy,z=oz}
      else
        if is_ours then tf.position=U.Vector3(baseX,baseY,baseZ) end
        rec.last_shifted_pos=nil
        rec.last_shift_offset=nil
      end
    end
    local yaw=rec.yaw_deg or 0
    if rec.model_root then
      local mtf=rec.model_root.transform
      local mrot=mtf.localRotation
      if rec.model_final_rot and rec.model_base_rot and same_quat(mrot,rec.model_final_rot) then
        local mb=rec.model_base_rot
        mtf.localRotation=U.Quaternion(mb.x,mb.y,mb.z,mb.w)
        if math.abs(yaw)<=0.001 then rec.model_final_rot=nil end
      end
      if math.abs(yaw)>0.001 then
        local mbr=mtf.localRotation
        rec.model_base_rot={x=mbr.x,y=mbr.y,z=mbr.z,w=mbr.w}
        mtf.localRotation=U.Quaternion.Euler(0,yaw,0)*mbr
        local mfr=mtf.localRotation
        rec.model_final_rot={x=mfr.x,y=mfr.y,z=mfr.z,w=mfr.w}
      end
    end
  end)
  if not ok then state.last_error=tostring(err) end
end
function state.apply(vc,pct,base,cam,height_delta,horiz_delta,yaw_deg,model_root)
  if not state.precull_registered then install_precull() end
  local id=vc:GetInstanceID()
  local rec=state.records[id]
  if not rec then
    rec={vc=vc,cam=cam}
    state.records[id]=rec
  end
  rec.cam=cam
  rec.base=base
  rec.want=base*pct/100
  rec.pct=pct
  rec.mode='full'
  restore_other(rec, true)
  rec.want_height_delta=height_delta or 0
  rec.want_horiz_delta=horiz_delta or 0
  rec.want_yaw_deg=yaw_deg or 0
  rec.height_delta=rec.want_height_delta
  rec.horiz_delta=rec.want_horiz_delta
  rec.yaw_deg=rec.want_yaw_deg
  rec.model_root=model_root
  state.active_id=id
  state.pct=pct
  state.main=cam
  state.paused=false
  local actual=apply_lens(rec)
  local tfov=rec.cur_fov or rec.want
  if cam then
    pcall(function() cam.fieldOfView=tfov end)
    rec.last_cam_fov=tfov
  end
  rec.closeup_native=nil
  rec.closeup_target=nil
  if not state.registered then
    local ok=pcall(function() U.Canvas.willRenderCanvases('+',state.render) end)
    if ok then state.registered=true end
  end
  return true,rec.want,actual,rec.base,state.registered,state.main~=nil,rec.height_delta,rec.horiz_delta,rec.model_root~=nil,state.last_error and tostring(state.last_error) or '',state.precull_registered and true or false,state.precull_fired_once and true or false,state.precull_error or '',state.cm_registered and true or false,state.cm_fired_once and true or false,state.cm_error or '',rec.cur_fov or rec.want
end
function state.pause()
  state.paused=true
  if state.registered then
    pcall(function() U.Canvas.willRenderCanvases('-',state.render) end)
    state.registered=false
  end
  -- 保留 active_id：closeup() 还要靠它回到特写收力模式；真正卸载时由 restore_all() 清空。
  state.main=nil
  for _,rec in pairs(state.records) do
    restore_other(rec)
    restore_pending(rec)
    pcall(function()
      local lens=rec.vc.m_Lens
      lens.FieldOfView=rec.base
      rec.vc.m_Lens=lens
    end)
    if rec.cam then
      pcall(function()
        local tf=rec.cam.transform
        local prev=rec.last_shifted_pos
        local prevOff=rec.last_shift_offset
        if prev and prevOff then
          local pos=tf.position
          if math.abs(pos.x-prev.x)<0.00001 and math.abs(pos.y-prev.y)<0.00001 and math.abs(pos.z-prev.z)<0.00001 then
            tf.position=U.Vector3(pos.x-prevOff.x,pos.y-prevOff.y,pos.z-prevOff.z)
          end
        end
      end)
    end
    if rec.model_root and rec.model_base_rot and same_quat(rec.model_root.transform.localRotation,rec.model_final_rot) then
      pcall(function()
        local mb=rec.model_base_rot
        rec.model_root.transform.localRotation=U.Quaternion(mb.x,mb.y,mb.z,mb.w)
      end)
    end
    rec.last_shifted_pos=nil
    rec.last_shift_offset=nil
    rec.model_final_rot=nil
    rec.mode='paused'
    rec.last_cam_fov=nil
    rec.closeup_target=nil
  end
end
function state.closeup(strength,pct,height_delta,horiz_delta,yaw_deg,other_vc)
  if not state.precull_registered then install_precull() end
  local id=state.active_id
  if not id then return false end
  local rec=state.records[id]
  if not rec or not rec.cam then return false end
  strength=tonumber(strength) or 0
  if strength<0 then strength=0 elseif strength>1 then strength=1 end
  if pct~=nil then rec.pct=tonumber(pct) or rec.pct end
  if height_delta~=nil then rec.want_height_delta=tonumber(height_delta) or rec.want_height_delta end
  if horiz_delta~=nil then rec.want_horiz_delta=tonumber(horiz_delta) or rec.want_horiz_delta end
  if yaw_deg~=nil then rec.want_yaw_deg=tonumber(yaw_deg) or rec.want_yaw_deg end
  if other_vc==false then restore_other(rec) elseif other_vc then attach_other(rec, other_vc) end
  if rec.mode~='closeup' then
    rec.last_cam_fov=nil
    rec.other_last_written=nil
    rec.closeup_native=nil
    rec.closeup_target=nil
  end
  rec.mode='closeup'
  rec.closeup_strength=strength
  -- 特写里不撤效果，只按“特写效果强度”收小：机位高度、水平偏移、角色偏转都乘这个比例。
  rec.horiz_delta=(rec.want_horiz_delta or 0)*strength
  rec.height_delta=(rec.want_height_delta or 0)*strength
  rec.yaw_deg=(rec.want_yaw_deg or 0)*strength
  state.main=rec.cam
  state.paused=false
  if not state.registered then
    local ok=pcall(function() U.Canvas.willRenderCanvases('+',state.render) end)
    if ok then state.registered=true end
  end
  return true,rec.want,rec.closeup_target or -1,state.registered,state.main~=nil,rec.height_delta,rec.horiz_delta,rec.yaw_deg,rec.model_root~=nil,rec.closeup_native or -1,rec.closeup_target or -1,state.precull_registered and true or false,state.precull_fired_once and true or false,state.precull_error or '',state.cm_registered and true or false,state.cm_fired_once and true or false,state.cm_error or ''
end
function state.resume_full(pct,height_delta,horiz_delta,yaw_deg,other_vc)
  if not state.precull_registered then install_precull() end
  local id=state.active_id
  if not id then return false end
  local rec=state.records[id]
  if not rec or not rec.cam then return false end
  if pct~=nil then rec.pct=tonumber(pct) or rec.pct end
  if height_delta~=nil then rec.want_height_delta=tonumber(height_delta) or rec.want_height_delta end
  if horiz_delta~=nil then rec.want_horiz_delta=tonumber(horiz_delta) or rec.want_horiz_delta end
  if yaw_deg~=nil then rec.want_yaw_deg=tonumber(yaw_deg) or rec.want_yaw_deg end
  if other_vc==false then restore_other(rec) elseif other_vc then attach_other(rec, other_vc) end
  -- 战斗锁定/跟随镜头保持大世界那套完整效果（绝对 FOV 39°＋全量偏移＋偏转）。
  rec.want=(rec.base or 60)*(rec.pct or 100)/100
  rec.height_delta=rec.want_height_delta or 0
  rec.horiz_delta=rec.want_horiz_delta or 0
  rec.yaw_deg=rec.want_yaw_deg or 0
  rec.mode='full'
  rec.other_last_written=nil
  rec.closeup_native=nil
  rec.closeup_target=nil
  rec.closeup_strength=nil
  state.main=rec.cam
  state.paused=false
  if not state.registered then
    local ok=pcall(function() U.Canvas.willRenderCanvases('+',state.render) end)
    if ok then state.registered=true end
  end
  local actual=apply_lens(rec)
  local tfov=rec.cur_fov or rec.want
  rec.cam.fieldOfView=tfov
  rec.last_cam_fov=tfov
  return true,rec.want,actual,state.registered,state.main~=nil,state.precull_registered and true or false,state.precull_fired_once and true or false,state.precull_error or '',state.cm_registered and true or false,state.cm_fired_once and true or false,state.cm_error or ''
end
function state.restore_all()
  state.paused=true
  if state.registered then
    pcall(function() U.Canvas.willRenderCanvases('-',state.render) end)
    state.registered=false
  end
  state.active_id=nil
  local restored=0
  for _,rec in pairs(state.records) do
    restore_other(rec)
    restore_pending(rec)
    local ok=pcall(function()
      local lens=rec.vc.m_Lens
      lens.FieldOfView=rec.base
      rec.vc.m_Lens=lens
      if rec.cam then
        local tf=rec.cam.transform
        local prev=rec.last_shifted_pos
        local prevOff=rec.last_shift_offset
        if prev and prevOff then
          local pos=tf.position
          if math.abs(pos.x-prev.x)<0.00001 and math.abs(pos.y-prev.y)<0.00001 and math.abs(pos.z-prev.z)<0.00001 then
            tf.position=U.Vector3(pos.x-prevOff.x,pos.y-prevOff.y,pos.z-prevOff.z)
          end
        end
      end
      if rec.model_root and same_quat(rec.model_root.transform.localRotation,rec.model_final_rot) and rec.model_base_rot then
        local mb=rec.model_base_rot
        rec.model_root.transform.localRotation=U.Quaternion(mb.x,mb.y,mb.z,mb.w)
      end
    end)
    if ok then restored=restored+1 end
  end
  state.main=nil
  return restored
end
function state.dispose()
  local n=state.restore_all()
  if state.precull_registered then
    pcall(function() U.Camera.onPreCull=state.precull_old end)
    pcall(function() U.Camera.onPreRender=state.prerender_old end)
    state.precull_registered=false
  end
  if state.cm_registered then
    pcall(function() CS.Cinemachine.CinemachineCore.CameraUpdatedEvent=CS.Cinemachine.CinemachineCore.CameraUpdatedEvent-state.cm_cb end)
    pcall(function() CS.Cinemachine.CinemachineCore.CameraUpdatedEvent:Remove(state.cm_cb) end)
    pcall(function() CS.Cinemachine.CinemachineCore.remove_CameraUpdatedEvent(state.cm_cb) end)
    state.cm_registered=false
  end
  state.records={}
  rawset(_G,'__AZURLUA_CAMERA_ZOOM',nil)
  return n
end
rawset(_G,'__AZURLUA_CAMERA_ZOOM',state)
return true
]==]

local manager_type, manager, env, state_ready, records, last_report, last_log, last_vc_id, paused_for_other, closeup_reported, vc_field_name
local hotkey_prev, user_enabled = false, true

local function log_once(ctx, key, message)
  if last_log[key] == message then return end
  last_log[key] = message
  ctx.log(message)
end

local function report(ctx, state, message)
  local value = state .. '\n' .. message
  if last_report == value then return end
  last_report = value
  ctx.report(state, message)
end

local function identity(g, obj)
  local ok, hash = pcall(g.invoke, obj, 'GetHashCode', {})
  if ok and type(hash) == 'number' then
    return tostring(obj) .. ':' .. tostring(hash)
  end
  return tostring(obj)
end

local function read_number(g, obj, field)
  local ok, value = pcall(g.get, obj, field)
  if not ok then return nil, tostring(value) end
  if type(value) ~= 'number' then return nil, 'expected number, got ' .. type(value) end
  return value
end

local function raw(game, environment, source, chunk)
  local result = game.invoke(environment, 'DoString', {'System.String','System.String','XLua.LuaTable'}, source, chunk or '@camera.zoom', nil)
  local rows = { n = 0 }
  if result then
    local iterator = game.invoke(result, 'GetEnumerator', {})
    while game.invoke(iterator, 'MoveNext', {}) do
      rows.n = rows.n + 1
      rows[rows.n] = game.invoke(iterator, 'get_Current', {})
    end
  end
  return rows
end

local function execute(game, environment, source, chunk, bindings)
  if not bindings then return raw(game, environment, source, chunk) end
  assert(#bindings <= 32, 'Too many bindings')
  local frame = raw(game, environment, 'local a=CS.System.Array.CreateInstance(typeof(CS.System.Object),' .. #bindings .. '); local s=rawget(_G,"__AZURLUA_CAMERA_ZOOM"); s.args=a; return a', '@camera.zoom/bind')[1]
  local ok, result = pcall(function()
    for i, value in ipairs(bindings) do
      game.invoke(frame, 'SetValue', {'System.Object','System.Int32'}, value, i - 1)
    end
    return raw(game, environment, 'local __args=rawget(_G,"__AZURLUA_CAMERA_ZOOM").args;\n' .. source, chunk)
  end)
  raw(game, environment, 'local s=rawget(_G,"__AZURLUA_CAMERA_ZOOM"); if s then s.args=nil end', '@camera.zoom/clear')
  if not ok then error(result) end
  return result
end

local function get_env(g)
  if env then return env end
  local manager_class = g.find('Lens.Gameplay.Managers', 'LuaShitManager')
  if not manager_class then return nil, 'LuaShitManager unavailable' end
  local player_manager = g.invoke(manager_class, 'get_PlayerManager', {})
  if not player_manager then return nil, 'PlayerManager unavailable' end
  local e = g.get(player_manager, 'luaEnv')
  if not e then return nil, 'game luaEnv unavailable' end
  env = e
  return env
end

local function pause_for_other(ctx, g)
  if state_ready and env and not paused_for_other then
    local ok, err = pcall(raw, g, env, 'local s=rawget(_G,"__AZURLUA_CAMERA_ZOOM"); if s and s.pause then s.pause() end', '@camera.zoom/pause')
    if ok then
      paused_for_other = true
      log_once(ctx, 'tactics_pause', 'paused_for_other_camera')
    else
      log_once(ctx, 'pause_error', 'pause_failed ' .. tostring(err))
    end
  end
end

local function get_hero_root(g, environment)
  local rows = raw(g, environment, 'return CS.Lens.Gameplay.Modules.Azur.AzurWorld.playerMgr.myPlayerData:GetFormationHero()', '@camera.zoom/hero')
  local fh = rows and rows[1]
  if not fh then return nil end
  local ok, h = pcall(g.invoke, fh, 'GetHeroEntity', {})
  if not ok or not h then return nil end
  local okv, valid = pcall(g.invoke, h, 'IsValid', {})
  if okv and valid == false then return nil end
  local oke, entity = pcall(g.invoke, h, 'get_entity', {})
  if not oke or not entity then return nil end
  local okm, model = pcall(g.get, entity, 'm_model')
  if not okm or not model then return nil end
  local okr, root = pcall(g.invoke, model, 'get_gameObject', {})
  if not okr then return nil end
  return root
end

local function fetch_vc_field(g, tactics, name)
  local ok, value = pcall(g.get, tactics, name)
  if not ok or not value then
    local ok2, value2 = pcall(g.invoke, tactics, 'get_' .. name, {})
    if ok2 then value = value2 else value = nil end
  end
  if not value then return nil end
  local ok3, lens = pcall(g.get, value, 'm_Lens')
  if ok3 and lens then return value end
  return nil
end

local function get_tactic_vc(g, tactics)
  if vc_field_name then
    local v = fetch_vc_field(g, tactics, vc_field_name)
    if v then return v end
  end
  local names = {'cineMachineCamera', 'm_cineMachineCamera', 'virtualCamera', 'm_virtualCamera', 'cineCamera', 'm_cineCamera', 'camera', 'm_camera'}
  for _, name in ipairs(names) do
    local v = fetch_vc_field(g, tactics, name)
    if v then
      vc_field_name = name
      return v
    end
  end
  return nil
end

local function run_tactic_state(g, env, other_vc, func, args, chunk)
  local head = 'local s=rawget(_G,"__AZURLUA_CAMERA_ZOOM"); if s and s.' .. func .. ' then return s.' .. func .. '(' .. args .. ', __args[0]) end return false'
  -- 用 execute 把活动虚拟相机对象绑进游戏 Lua；拿不到时传 false，让状态机清掉旧 vc 走主相机兜底。
  return execute(g, env, head, chunk, { other_vc or false })
end

local function apply(ctx)
  local pct = ctx.setting('zoom_percent', 85)
  if type(pct) ~= 'number' or pct < 40 or pct > 100 then pct = 85 end
  local rider_pct = ctx.setting('rider_zoom_percent', 62)
  if type(rider_pct) ~= 'number' or rider_pct < 40 or rider_pct > 100 then rider_pct = 62 end
  local height_cm = ctx.setting('height_offset_cm', -20)
  if type(height_cm) ~= 'number' or height_cm < -100 or height_cm > 100 then height_cm = -20 end
  local height_delta = height_cm / 100
  local horiz_cm = ctx.setting('horizontal_shift_cm', 0)
  if type(horiz_cm) ~= 'number' or horiz_cm < -100 or horiz_cm > 100 then horiz_cm = 0 end
  local horiz_delta = horiz_cm / 100
  local rider_height_cm = ctx.setting('rider_height_offset_cm', height_cm)
  if type(rider_height_cm) ~= 'number' or rider_height_cm < -100 or rider_height_cm > 100 then rider_height_cm = height_cm end
  local rider_horiz_cm = ctx.setting('rider_horizontal_shift_cm', horiz_cm)
  if type(rider_horiz_cm) ~= 'number' or rider_horiz_cm < -100 or rider_horiz_cm > 100 then rider_horiz_cm = horiz_cm end
  -- v0.3.2 起角色偏转设置已移除，yaw 固定 0（不再读取旧键 orbit_yaw_deg）。
  local yaw_deg = 0
  local closeup_pct = ctx.setting('closeup_strength_percent', 20)
  if type(closeup_pct) ~= 'number' or closeup_pct < 0 or closeup_pct > 100 then closeup_pct = 20 end
  local closeup_strength = closeup_pct / 100

  local g = ctx.game
  if ctx.world_ready and not ctx.world_ready() then
    pause_for_other(ctx, g)
    report(ctx, 'loading', '等待大世界主相机')
    log_once(ctx, 'world', 'waiting_for_world')
    return
  end

  if not manager_type then
    local ok, value = pcall(g.find, 'Lens.Framework.Managers', 'CameraManager')
    if ok then manager_type = value end
    if not manager_type then
      report(ctx, 'loading', '等待 CameraManager')
      log_once(ctx, 'manager', 'manager_type_unavailable detail=' .. tostring(value))
      return
    end
  end

  if not manager then
    local ok, value = pcall(g.invoke, manager_type, 'get_Instance', {})
    if ok then manager = value end
    if not manager then
      report(ctx, 'loading', '等待 CameraManager 实例')
      log_once(ctx, 'manager', 'manager_instance_unavailable detail=' .. tostring(value))
      return
    end
  end

  local got, tactics = pcall(g.get, manager, 'm_currentTactics')
  if not got or not tactics then
    manager = nil
    report(ctx, 'loading', '等待大世界主相机')
    log_once(ctx, 'tactics', 'no_current_tactics detail=' .. tostring(tactics))
    return
  end

  local tactic_type = tostring(tactics)
  if tactic_type ~= TARGET_TYPE then
    if FULL_EFFECT_TACTICS[tactic_type] and state_ready and env then
      local other_vc = get_tactic_vc(g, tactics)
      local use_pct = pct
      local use_height_cm = height_cm
      local use_horiz_cm = horiz_cm
      if tactic_type == RIDER_TYPE then use_pct = rider_pct end
      if tactic_type == RIDER_TYPE then
        use_height_cm = rider_height_cm
        use_horiz_cm = rider_horiz_cm
      end
      local full_args = ('%.4f, %.4f, %.4f, %.4f'):format(use_pct, use_height_cm / 100, use_horiz_cm / 100, yaw_deg)
      local ok_call, res = pcall(run_tactic_state, g, env, other_vc, 'resume_full', full_args, '@camera.zoom/resume_full')
      if ok_call and res and res[1] == true then
        paused_for_other = false
        local want = tonumber(res[2]) or 0
        local label = (tactic_type == RIDER_TYPE) and '坐骑' or '战斗锁定/跟随'
        report(ctx, 'active', (label .. '镜头：保持完整效果（FOV %.0f%% → %.1f°，机位高度 %d cm，水平偏移 %d cm）'):format(use_pct, want, use_height_cm, use_horiz_cm))
        log_once(ctx, 'full_' .. tactic_type, ('full_effect_tactic %s pct=%.0f want=%.1f canvas_hook=%s main_cam=%s height_cm=%s horiz_cm=%s yaw_deg=%s other_vc=%s precull_registered=%s precull_fired=%s precull_error=%s cm_registered=%s cm_fired=%s cm_error=%s'):format(tactic_type, use_pct, want, tostring(res[4]), tostring(res[5]), tostring(use_height_cm), tostring(use_horiz_cm), tostring(yaw_deg), other_vc and 'yes' or 'no', tostring(res[6]), tostring(res[7]), tostring(res[8]), tostring(res[9]), tostring(res[10]), tostring(res[11])))
        return
      end
      log_once(ctx, 'resume_full_fail', 'resume_full_failed ' .. tostring(ok_call and res and res[1] or res))
    end
    if KEEP_ACTIVE_TACTICS[tactic_type] and state_ready and env then
      local other_vc = get_tactic_vc(g, tactics)
      local closeup_args = ('%.4f, %.4f, %.4f, %.4f, %.4f'):format(closeup_strength, pct, height_delta, horiz_delta, yaw_deg)
      local ok_call, res = pcall(run_tactic_state, g, env, other_vc, 'closeup', closeup_args, '@camera.zoom/closeup')
      if ok_call and res and res[1] == true then
        paused_for_other = false
        local native = tonumber(res[10]) or -1
        local target = tonumber(res[11]) or -1
        local scaled_h = (tonumber(res[6]) or 0) * 100
        local scaled_x = (tonumber(res[7]) or 0) * 100
        local scaled_yaw = tonumber(res[8]) or 0
        report(ctx, 'active', ('特写镜头：保留 %.0f%% 的效果（机位高度 %.1f cm，水平偏移 %.1f cm，角色偏转 %.1f°），FOV 按该镜头原生值温和拉近'):format(closeup_pct, scaled_h, scaled_x, scaled_yaw))
        if native > 0 and not closeup_reported[tactic_type] then
          closeup_reported[tactic_type] = true
          ctx.log(('closeup_scaled_tactic %s strength_pct=%d height_cm=%.1f horiz_cm=%.1f yaw_deg=%.1f canvas_hook=%s main_cam=%s native_fov=%.1f target_fov=%.1f other_vc=%s precull_registered=%s precull_fired=%s precull_error=%s cm_registered=%s cm_fired=%s cm_error=%s'):format(tactic_type, closeup_pct, scaled_h, scaled_x, scaled_yaw, tostring(res[4]), tostring(res[5]), native, target, other_vc and 'yes' or 'no', tostring(res[12]), tostring(res[13]), tostring(res[14]), tostring(res[15]), tostring(res[16]), tostring(res[17])))
        end
        return
      end
      log_once(ctx, 'closeup_fail', 'closeup_failed ' .. tostring(ok_call and res and res[1] or res))
    end
    pause_for_other(ctx, g)
    report(ctx, 'ready', '其他相机接管中；回大世界后应用')
    log_once(ctx, 'tactics', 'other_tactics ' .. tactic_type)
    return
  end

  local key = identity(g, tactics)
  local rec = records[key]
  if not rec then
    local original, original_error = read_number(g, tactics, 'BigWorldFOV')
    if not original then
      report(ctx, 'loading', '读取原始 FOV 失败，等待重试')
      log_once(ctx, 'read', 'original_fov_read_failed error=' .. tostring(original_error))
      return
    end
    rec = { obj = tactics, original = original }
    records[key] = rec
    log_once(ctx, 'original', ('original_bigworld_fov=%.1f tactics=%s'):format(original, tactic_type))
  end

  local want = rec.original * pct / 100
  if want < 20 then want = 20 end
  if want > 120 then want = 120 end

  local current, current_error = read_number(g, tactics, 'BigWorldFOV')
  if not current then
    report(ctx, 'loading', '读取 FOV 失败，等待重试')
    log_once(ctx, 'read_current', 'current_fov_read_failed error=' .. tostring(current_error))
    return
  end
  if math.abs(current - want) > 0.02 then
    local ok, result = pcall(g.set, tactics, 'BigWorldFOV', want)
    if not ok or result == false then
      report(ctx, 'loading', '写入 FOV 失败，等待重试')
      log_once(ctx, 'set', 'fov_set_failed result=' .. tostring(result))
      return
    end
  end

  local vc_ok, vc = pcall(g.get, tactics, 'cineMachineCamera')
  if not vc_ok or not vc then
    report(ctx, 'loading', '等待虚拟相机')
    log_once(ctx, 'vc', 'cineMachineCamera_unavailable detail=' .. tostring(vc))
    return
  end
  local id_ok, vc_id = pcall(g.invoke, vc, 'GetInstanceID', {})
  if id_ok and vc_id ~= last_vc_id then
    last_vc_id = vc_id
    log_once(ctx, 'vc_changed', 'vc_changed id=' .. tostring(vc_id))
  end
  local cam_ok, main_cam = pcall(g.invoke, manager_type, 'get_mainCamera', {})
  if not cam_ok or not main_cam then
    report(ctx, 'loading', '等待主相机')
    log_once(ctx, 'main_cam', 'main_camera_unavailable detail=' .. tostring(main_cam))
    return
  end

  local environment, env_error = get_env(g)
  if not environment then
    report(ctx, 'loading', '等待游戏 Lua 环境')
    log_once(ctx, 'env', 'game_lua_env_unavailable detail=' .. tostring(env_error))
    return
  end
  if not state_ready then
    raw(g, environment, INIT_SOURCE, '@camera.zoom/init')
    state_ready = true
    log_once(ctx, 'env', 'game_lua_env_ready')
  end

  local hero_root = get_hero_root(g, environment)
  if not hero_root then
    report(ctx, 'loading', '等待角色模型')
    log_once(ctx, 'hero_root', 'hero_model_root_unavailable')
    return
  end

  local result = execute(g, environment,
    'return __AZURLUA_CAMERA_ZOOM.apply(__args[0], ' .. ('%.4f'):format(pct) .. ', ' .. ('%.4f'):format(rec.original) .. ', __args[1], ' .. ('%.4f'):format(height_delta) .. ', ' .. ('%.4f'):format(horiz_delta) .. ', ' .. ('%.4f'):format(yaw_deg) .. ', __args[2])',
    '@camera.zoom/apply', { vc, main_cam, hero_root })
  paused_for_other = false
  local ok = result and result[1] == true
  local want_lens = tonumber(result and result[2])
  local actual_lens = tonumber(result and result[3])
  local cur_lens = tonumber(result and result[17]) or want_lens
  local original_lens = tonumber(result and result[4])
  local canvas_hook = result and result[5] == true
  local main_cam_ok = result and result[6] == true
  local height_shift = tonumber(result and result[7]) or height_delta
  local horiz_shift = tonumber(result and result[8]) or horiz_delta
  local model_ok = result and result[9] == true
  local render_error = tostring(result and result[10] or '')
  if not ok or not actual_lens then
    report(ctx, 'loading', '写入镜头 FOV 失败，等待重试')
    log_once(ctx, 'lens', 'lens_apply_failed ok=' .. tostring(ok) .. ' actual=' .. tostring(result and result[3]))
    return
  end

  if math.abs(actual_lens - cur_lens) <= 0.05 then
    if math.abs(cur_lens - want_lens) > 0.05 then
      -- 平滑过渡中：等缓到目标再报告/记录，避免日志刷屏
      return
    end
    local sign = height_cm >= 0 and '+' or ''
    local hsign = horiz_cm >= 0 and '+' or ''
    report(ctx, 'active', ('大世界视野：原 FOV 的 %d%%（%.1f° → %.1f°）；机位高度 %s%d cm；水平偏移 %s%d cm'):format(pct, original_lens or rec.original, actual_lens, sign, height_cm, hsign, horiz_cm))
    log_once(ctx, 'applied', ('fov_lens_applied scale_percent=%d lens_original=%.1f want=%.1f actual=%.1f canvas_hook=%s main_cam=%s height_cm=%s height_shift_m=%.3f horiz_cm=%s horiz_shift_m=%.3f yaw_deg=%s model_root=%s render_error=%s precull_registered=%s precull_fired=%s precull_error=%s cm_registered=%s cm_fired=%s cm_error=%s'):format(pct, original_lens or rec.original, want_lens, actual_lens, tostring(canvas_hook), tostring(main_cam_ok), tostring(height_cm), height_shift, tostring(horiz_cm), horiz_shift, tostring(yaw_deg), tostring(model_ok), render_error, tostring(result[11]), tostring(result[12]), tostring(result[13]), tostring(result[14]), tostring(result[15]), tostring(result[16])))
  else
    report(ctx, 'loading', '镜头 FOV 尚未生效，等待重试')
    log_once(ctx, 'verify', 'lens_readback_mismatch want=' .. tostring(want_lens) .. ' actual=' .. tostring(actual_lens))
  end
end

function mod.on_start(ctx)
  manager_type = nil
  manager = nil
  env = nil
  state_ready = false
  records = {}
  last_report = nil
  last_log = {}
  closeup_reported = {}
  vc_field_name = nil
  last_vc_id = nil
  paused_for_other = false
  hotkey_prev = false
  user_enabled = true
  log_once(ctx, 'init', 'started')
  report(ctx, 'loading', '等待大世界主相机')
end

function mod.on_tick(ctx, dt)
  -- 一键启停热键（默认 F8=119）：上升沿取反，关闭=立即恢复原生并停用，再按=重新启用
  local vk = ctx.setting('toggle_key_vk', 119)
  if type(vk) ~= 'number' or vk < 0 or vk > 255 then vk = 119 end
  local pressed = false
  if vk > 0 and ctx.key_down then
    local okk, value = pcall(ctx.key_down, vk)
    pressed = okk and (value == true or value == 1)
  end
  if pressed and not hotkey_prev then
    user_enabled = not user_enabled
    ctx.log(('hotkey_toggle enabled=%s vk=%d'):format(tostring(user_enabled), vk))
    if not user_enabled then
      if state_ready and env then
        local okp, errp = pcall(raw, ctx.game, env, 'local s=rawget(_G,"__AZURLUA_CAMERA_ZOOM"); if s and s.pause then s.pause() end', '@camera.zoom/hotkey_pause')
        if not okp then ctx.log('hotkey_pause_failed ' .. tostring(errp)) end
      end
      paused_for_other = true
      report(ctx, 'ready', '已一键关闭（再按热键恢复）')
    else
      paused_for_other = false
      last_report = nil
      report(ctx, 'loading', '已一键恢复，正在应用…')
    end
  end
  hotkey_prev = pressed
  if not user_enabled then return end

  local ok, err = pcall(apply, ctx)
  if not ok then
    report(ctx, 'loading', 'FOV 模组出错，等待重试（详情看日志）')
    log_once(ctx, 'error', 'tick_error ' .. tostring(err))
  end
end

function mod.on_stop(ctx)
  local g = ctx.game
  if env then
    local ok, res = pcall(raw, g, env, 'local s=rawget(_G,"__AZURLUA_CAMERA_ZOOM"); if s and s.dispose then return s.dispose() end return 0', '@camera.zoom/dispose')
    if ok then
      ctx.log('dispose_lens_state ok')
    else
      ctx.log('dispose_lens_state_failed ' .. tostring(res))
    end
  end
  local restored, failed = 0, 0
  if records then
    for key, rec in pairs(records) do
      local ok, result = pcall(g.set, rec.obj, 'BigWorldFOV', rec.original)
      if ok and result ~= false then
        restored = restored + 1
      else
        failed = failed + 1
        ctx.log('restore_fov_failed key=' .. tostring(key) .. ' error=' .. tostring(result))
      end
    end
  end
  ctx.log(('stopped restored_fov=%d failed_fov=%d'):format(restored, failed))
  records = {}
  manager = nil
  manager_type = nil
  env = nil
  state_ready = false
  return true
end

return mod

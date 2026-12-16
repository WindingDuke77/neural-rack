-- Floating name labels over showcase items (!nrack showcase).
local list, nextScan = {}, 0
surface.CreateFont("NRACK.Showcase", { font = "Roboto", size = 26, weight = 600, extended = true })
local BG, TXT = Color(10, 12, 15, 255), Color(236, 239, 244)

hook.Add("PostDrawTranslucentRenderables", "NRACK.Showcase", function(depth, sky)
    if sky then return end
    if CurTime() > nextScan then
        nextScan = CurTime() + 1
        list = {}
        for _, e in ipairs(ents.GetAll()) do if e:GetNWString("nrShowcase", "") ~= "" then list[#list + 1] = e end end
    end
    if #list == 0 then return end
    local eye = EyePos()
    for i = 1, #list do
        local e = list[i]
        if IsValid(e) and eye:DistToSqr(e:GetPos()) < 700 * 700 then
            local top = e:LocalToWorld(Vector(0, 0, e:OBBMaxs().z + 3))
            local ang = (eye - top):Angle()
            ang = Angle(0, ang.y - 90, 90)
            cam.Start3D2D(top, ang, 0.05)
                -- outlined text only: a background box drew as a dark bar whenever the text failed to show through it
                draw.SimpleTextOutlined(e:GetNWString("nrShowcase"), "NRACK.Showcase", 0, -16, TXT, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 2, BG)
            cam.End3D2D()
        end
    end
end)
